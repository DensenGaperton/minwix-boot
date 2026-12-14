-- ============================================================
--  MINWIX testpost - проверка POST с ПК (диагностика 422)
--  Использование:
--    wget https://raw.githubusercontent.com/DensenGaperton/minwix-boot/main/testpost.lua tp
--    tp
--  Три способа отправить один и тот же комментарий в issue #1.
--  Печатает HTTP-код и начало ответа каждого. Тестовые комментарии
--  пустые (ops = []), ноут их безопасно проигнорирует.
-- ============================================================
local URL = "https://api.github.com/repos/DensenGaperton/minwix-spy/issues/1/comments"
local BODY = '{"v":1,"pc":"0","ops":[]}'

-- токен берём из minwix.cfg (install.lua кладёт его туда)
local TOKEN = ""
do
  if fs.exists("minwix.cfg") then
    local h = fs.open("minwix.cfg", "r")
    if h then
      local raw = h.readAll(); h.close()
      local ok, c = pcall(textutils.unserialiseJSON, raw or "")
      if ok and type(c) == "table" and type(c.token) == "string" then
        TOKEN = c.token
      end
    end
  end
end
if TOKEN == "" then
  printError("testpost: minwix.cfg not found / no token - run install first")
  return
end

local HDR = {
  ["Content-Type"] = "application/json",
  ["Authorization"] = "token " .. TOKEN,
  ["User-Agent"] = "minwix-test",
}

local function show(label, code, text)
  print(label .. " -> HTTP " .. tostring(code) .. " | " ..
        tostring(text or ""):sub(1, 100))
end

-- A) классический http.post(url, body, headers) - синхронный
local okA, resA = pcall(http.post, URL, BODY, HDR)
if okA and resA then
  local code
  pcall(function() code = resA.getResponseCode() end)
  local text
  pcall(function() text = resA.readAll() end)
  pcall(function() resA.close() end)
  show("A http.post       ", code, text)
else
  print("A http.post       -> ERROR " .. tostring(resA))
end

-- B) http.request{...} с method="POST" - асинхронный
local function async(label, opts)
  local ok, err = pcall(http.request, opts)
  if not ok then
    print(label .. " -> START ERROR " .. tostring(err))
    return
  end
  local timer = os.startTimer(20)
  while true do
    local ev, a1, a2 = os.pullEvent()
    if (ev == "http_success" or ev == "http_failure") and a1 == opts.url then
      if ev == "http_failure" then
        print(label .. " -> FAILURE " .. tostring(a2))
      else
        local code
        pcall(function() code = a2.getResponseCode() end)
        local text
        pcall(function() text = a2.readAll() end)
        pcall(function() a2.close() end)
        show(label, code, text)
      end
      return
    elseif ev == "timer" and a1 == timer then
      print(label .. " -> TIMEOUT (нет события)")
      return
    end
  end
end

async("B request+method   ", { url = URL, method = "POST",
                               body = BODY, headers = HDR })
-- C) http.request{...} без method (тело есть - POST по умолчанию?)
async("C request no-method", { url = URL, body = BODY, headers = HDR })

print("testpost done")
