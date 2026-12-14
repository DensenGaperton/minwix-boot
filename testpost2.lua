-- ============================================================
--  MINWIX testpost2 - глубокая диагностика 422 (см. testpost.lua)
--  Использование:
--    wget https://raw.githubusercontent.com/DensenGaperton/minwix-boot/main/testpost2.lua tp2
--    tp2
--  Что проверяем:
--   D) POST /search - ответ 200 ТОЛЬКО если тело дошло (GitHub
--      требует JSON {"query": ...}; пустое тело -> 422);
--   E) POST /markdown - то же для {"text": ...};
--   F) PUT-создание файла test.txt в приватном репо (запасной
--      канал данных, если POST сломан насовсем);
--   G) DELETE временного файла test.txt (метод БЕЗ тела);
--   H) заголовки ответа - видно, не стоит ли промежуточный прокси.
-- ============================================================
local OWNER, REPO = "DensenGaperton", "minwix-spy"
local MARKDOWN = "https://api.github.com/markdown"
local PUTURL = "https://api.github.com/repos/" .. OWNER .. "/" .. REPO ..
               "/contents/minwix_test.txt"
local GETURL = "https://api.github.com/repos/" .. OWNER .. "/" .. REPO ..
               "/contents/minwix_test.txt"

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
  printError("testpost2: minwix.cfg not found / no token")
  return
end

local HDR = {
  ["Content-Type"] = "application/json",
  ["Authorization"] = "token " .. TOKEN,
  ["User-Agent"] = "minwix-test",
}

local function readResp(h)
  local code, hdrs, text
  pcall(function() code = h.getResponseCode() end)
  pcall(function() hdrs = h.getResponseHeaders() end)
  pcall(function() text = h.readAll() end)
  pcall(function() h.close() end)
  return code, hdrs, text
end

-- асинхронный запрос; ждёт СВОЁ событие по URL (все запросы разные)
local function req(label, opts, timeout)
  local ok, err = pcall(http.request, opts)
  if not ok then
    print(label .. " -> START ERROR " .. tostring(err))
    return nil
  end
  local timer = os.startTimer(timeout or 20)
  while true do
    local ev, a1, a2 = os.pullEvent()
    if (ev == "http_success" or ev == "http_failure") and a1 == opts.url then
      if ev == "http_failure" then
        print(label .. " -> FAILURE " .. tostring(a2))
        return nil
      end
      local code, hdrs, text = readResp(a2)
      print(label .. " -> HTTP " .. tostring(code) .. " | " ..
            tostring(text or ""):sub(1, 90))
      return code, hdrs
    elseif ev == "timer" and a1 == timer then
      print(label .. " -> TIMEOUT (нет события)")
      return nil
    end
  end
end

-- base64 для PUT: содержимое всегда одно ("hello"), готовая строка
local B64_HELLO = "aGVsbG8="

-- D) POST-комментарий (тот же эндпоинт, что падал): тело {"body": "..."}
--    дошло -> 201; НЕ дошло -> 422 "body wasn't supplied"
req("D post comment     ",
    { url = "https://api.github.com/repos/" .. OWNER .. "/" .. REPO ..
            "/issues/1/comments",
      method = "POST", body = '{"body":"tp2-probe"}', headers = HDR })

-- E) POST /markdown: тело {"text": "..."} -> 200 = дошло
req("E post markdown    ",
    { url = MARKDOWN, method = "POST",
      body = '{"text":"hello"}', headers = HDR })

-- F) PUT-создание файла: канал данных, если POST сломан
local sha = nil
do
  local code, _, text = req("F get existing    ",
      { url = GETURL, method = "GET", headers = HDR })
  if code == 200 then
    local ok, meta = pcall(textutils.unserialiseJSON, text or "")
    if ok and type(meta) == "table" then sha = meta.sha end
  end
end
local putBody = { message = "minwix test", content = B64_HELLO }
if sha then putBody.sha = sha end
req("F put test.txt     ",
    { url = PUTURL, method = "PUT",
      body = textutils.serialiseJSON(putBody), headers = HDR })

-- G) DELETE (метод без тела): сначала GET, чтобы взять sha
do
  local code, _, text = req("G get for sha     ",
      { url = GETURL, method = "GET", headers = HDR })
  if code == 200 then
    local ok, meta = pcall(textutils.unserialiseJSON, text or "")
    if ok and type(meta) == "table" and meta.sha then
      req("G delete test.txt  ",
          { url = PUTURL, method = "DELETE",
            body = textutils.serialiseJSON(
              { message = "minwix test del", sha = meta.sha }),
            headers = HDR })
    else
      print("G delete           -> файла нет, пропускаю")
    end
  else
    print("G delete           -> файла нет (GET " .. tostring(code) .. ")")
  end
end

-- H) заголовки ответа: если есть Server: cloudflare/иное - на пути прокси
do
  local _, hdrs = req("H headers         ",
      { url = GETURL, method = "GET", headers = HDR })
  if type(hdrs) == "table" then
    for _, k in ipairs({ "server", "via", "x-served-by", "x-cache" }) do
      for hk, hv in pairs(hdrs) do
        if tostring(hk):lower() == k then
          print("  hdr " .. k .. " = " .. tostring(hv))
        end
      end
    end
  end
end

print("testpost2 done")
