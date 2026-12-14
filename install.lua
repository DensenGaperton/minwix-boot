-- ============================================================
--  MINWIX install - установка шпионского ПК (GitHub-мост)
--  Использование в терминале ПК (токен GitHub - поле gh_token
--  из server/config.json на ноутбуке):
--
--    wget https://raw.githubusercontent.com/DensenGaperton/minwix-boot/main/install.lua install
--    install <токен>
--
--  Что делает:
--   1) пишет minwix.cfg (репозиторий + токен) - его читают
--      export.lua и startup.lua;
--   2) качает export.lua и startup.lua из приватного репозитория
--      через GitHub API (raw.githubusercontent.com для приватных
--      репозиториев отдаёт 404 без токена);
--   3) перезаписывает СТАРЫЕ файлы без расширения ("export",
--      "startup"), если они есть - иначе boot может поднять
--      старую REST-версию;
--   4) перезагружает ПК - startup запустит export.
--  Повторный запуск просто обновляет файлы.
-- ============================================================
local args = { ... }
local TOKEN = args[1]
local OWNER, REPO = "DensenGaperton", "minwix-spy"
local ISSUE_DATA, ISSUE_CMD = 1, 2
local API = "https://api.github.com"

if not TOKEN or TOKEN == "" then
  printError("usage: install <github token>")
  printError("token = gh_token field from server/config.json (laptop)")
  return
end

-- один запрос к GitHub API с токеном (ждём свой ответ по URL)
local function apiGet(path)
  local url = API .. path
  local started, res = pcall(http.request, {
    url = url,
    headers = {
      ["Authorization"] = "token " .. TOKEN,
      ["User-Agent"]    = "minwix-install",
      ["Accept"]        = "application/vnd.github+json",
    },
  })
  if not started or not res then return nil, "cannot start request" end
  local timer = os.startTimer(30)
  while true do
    local ev, a1, a2 = os.pullEvent()
    if ev == "http_success" and a1 == url then
      local code = nil
      pcall(function() code = a2.getResponseCode() end)
      local body
      pcall(function() body = a2.readAll() end)
      pcall(function() a2.close() end)
      return code, body
    elseif ev == "http_failure" and a1 == url then
      return nil, "HTTP " .. tostring(a2)
    elseif ev == "timer" and a1 == timer then
      return nil, "timeout"
    end
  end
end

-- содержимое файла из репозитория (contents API -> base64)
-- ВАЖНО: в CC:Tweaked НЕТ textutils.unbase64 - декодируем сами
local B64 = {}
for i = 65, 90 do B64[string.char(i)] = i - 65 end          -- A-Z
for i = 97, 122 do B64[string.char(i)] = i - 97 + 26 end    -- a-z
for i = 48, 57 do B64[string.char(i)] = i - 48 + 52 end     -- 0-9
B64["+"] = 62; B64["/"] = 63

local function b64decode(data)
  data = data:gsub("%s+", "")
  local out, buf, bits = {}, 0, 0
  for i = 1, #data do
    local c = data:sub(i, i)
    if c == "=" then break end
    local v = B64[c]
    if v == nil then return nil end
    buf, bits = buf * 64 + v, bits + 6
    if bits >= 8 then
      bits = bits - 8
      out[#out + 1] = string.char(math.floor(buf / 2 ^ bits) % 256)
      buf = buf % 2 ^ bits
    end
  end
  return table.concat(out)
end

local function fetchFile(name)
  local code, body = apiGet("/repos/" .. OWNER .. "/" .. REPO ..
                            "/contents/" .. name)
  if code ~= 200 then return nil, "HTTP " .. tostring(code) end
  local ok, meta = pcall(textutils.unserialiseJSON, body or "")
  if not ok or type(meta) ~= "table" or type(meta.content) ~= "string" then
    return nil, "bad response"
  end
  local src = b64decode(meta.content)
  if type(src) ~= "string" or src == "" then return nil, "empty file" end
  return src
end

-- записать файл; старую копию без расширения синхронизируем, если есть
local function writeFile(name, src)
  local h = fs.open(name, "w")
  if not h then return false, "cannot write " .. name end
  h.write(src)
  h.close()
  if name:match("%.lua$") then
    local old = name:gsub("%.lua$", "")
    if old ~= name and fs.exists(old) and not fs.isDir(old) then
      local f = fs.open(old, "w")
      if f then f.write(src); f.close() end
    end
  end
  return true
end

-- 1) minwix.cfg
local cfg = { owner = OWNER, repo = REPO, token = TOKEN,
              issue_data = ISSUE_DATA, issue_cmd = ISSUE_CMD }
local okw, err = writeFile("minwix.cfg", textutils.serialiseJSON(cfg))
if not okw then
  printError("install: " .. tostring(err))
  return
end
print("install: minwix.cfg written")

-- 2) export.lua + startup.lua из приватного репозитория
local failed = false
for _, name in ipairs({ "export.lua", "startup.lua" }) do
  local src, ferr = fetchFile(name)
  if src then
    local wok, werr = writeFile(name, src)
    if wok then
      print("install: " .. name .. " ok (" .. #src .. " bytes)")
    else
      printError("install: " .. tostring(werr))
      failed = true
    end
  else
    printError("install: " .. name .. " failed: " .. tostring(ferr))
    failed = true
  end
end
if failed then
  printError("install: NOT rebooting - fix errors and rerun")
  return
end

-- 3) ребут: startup поднимет export
print("install: done, rebooting...")
sleep(1)
os.reboot()
