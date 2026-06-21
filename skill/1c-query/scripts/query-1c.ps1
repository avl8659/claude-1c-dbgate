<#
.SYNOPSIS
    Выполняет запрос к базе 1С через HTTP-сервис расширения ClaudeDBGate и печатает JSON.

.DESCRIPTION
    Читает baseUrl / authToken / user / password из config.json (на уровень выше скрипта),
    отправляет запрос на языке запросов 1С и выводит результат в JSON.

.PARAMETER Query
    Текст запроса на языке запросов 1С (только ВЫБРАТЬ).

.PARAMETER Params
    Хеш-таблица параметров запроса. Для ссылок/дат используйте обёртки, см. reference.md:
      @{ Дата = @{ _date = '2024-01-31T00:00:00' }; Контрагент = @{ _ref='Справочник.Контрагенты'; id='<guid>' } }

.PARAMETER Limit
    Максимум строк (по умолчанию 1000, максимум 10000 на стороне 1С).

.PARAMETER Ping
    Проверка связи и идентификация базы (GET /ping).

.EXAMPLE
    pwsh query-1c.ps1 -Ping

.EXAMPLE
    pwsh query-1c.ps1 "ВЫБРАТЬ ПЕРВЫЕ 5 Ссылка, Наименование ИЗ Справочник.Валюты"
#>
[CmdletBinding(DefaultParameterSetName = 'Query')]
param(
    [Parameter(Position = 0, ParameterSetName = 'Query')]
    [string]$Query,

    [Parameter(ParameterSetName = 'Query')]
    [hashtable]$Params,

    [Parameter(ParameterSetName = 'Query')]
    [int]$Limit = 1000,

    [Parameter(ParameterSetName = 'Ping')]
    [switch]$Ping,

    [string]$ConfigPath
)

$ErrorActionPreference = 'Stop'

if (-not $ConfigPath) {
    $root = if ($PSScriptRoot) { $PSScriptRoot }
            elseif ($PSCommandPath) { Split-Path -Parent $PSCommandPath }
            else { (Get-Location).Path }
    $ConfigPath = Join-Path $root '..\config.json'
}

$configHint = @"
Заполните config.json (шаблон config.example.json). Нужные поля:
  baseUrl    http://<host>/<publication>/hs/claude  (хост/IP сервера + имя публикации)
  authToken  X-Auth-Token; должен совпадать с ОжидаемыйТокен() в модуле расширения
  user       пользователь 1С (HTTP Basic-авторизация)
  password   пароль 1С
"@

if (-not (Test-Path $ConfigPath)) {
    Write-Error "Не найден config.json по пути '$ConfigPath'.`n$configHint"
    exit 1
}

$cfg = Get-Content -Raw -Path $ConfigPath | ConvertFrom-Json
$blob = $cfg | ConvertTo-Json -Compress
if ($blob -match '<' -or $blob -match 'REPLACE_WITH') {
    Write-Error "config.json '$ConfigPath' содержит плейсхолдеры — подключение не настроено.`n$configHint"
    exit 1
}
$baseUrl = $cfg.baseUrl.TrimEnd('/')

$headers = @{ 'X-Auth-Token' = $cfg.authToken }
if ($cfg.user) {
    $pair = "$($cfg.user):$($cfg.password)"
    $b64  = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair))
    $headers['Authorization'] = "Basic $b64"
}

try {
    if ($Ping) {
        $resp = Invoke-RestMethod -Method Get -Uri "$baseUrl/ping" -Headers $headers
    }
    else {
        if (-not $Query) { Write-Error 'Укажите текст запроса (параметр -Query) или используйте -Ping.'; exit 1 }
        $body = @{ query = $Query; limit = $Limit }
        if ($Params) { $body['params'] = $Params }
        $json = $body | ConvertTo-Json -Depth 20
        $resp = Invoke-RestMethod -Method Post -Uri "$baseUrl/query" -Headers $headers `
            -Body $json -ContentType 'application/json; charset=utf-8'
    }
    $resp | ConvertTo-Json -Depth 20
}
catch {
    Write-Error $_.Exception.Message
    if ($_.ErrorDetails -and $_.ErrorDetails.Message) { Write-Output $_.ErrorDetails.Message }
    exit 1
}
