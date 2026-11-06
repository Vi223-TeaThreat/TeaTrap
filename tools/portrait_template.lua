-- Холст для портрета Спутника в Aseprite: экран 640×360, портрет слева, как в Hades.
-- Запуск (из папки проекта):
--   Aseprite.exe -b --script-param out=art/портрет_спутника.aseprite
--     --script-param bg=<снимок игры 640×360> [--script-param preview=<схема.png>]
--     --script tools/portrait_template.lua
-- Готовый файл НЕ перезаписывается: в нём её рисунок. Пересобрать — `force=1`.

local p = app.params
local out = p.out
if out == nil or out == "" then
  print("НЕТ out: куда класть холст")
  return
end
if app.fs.isFile(out) and p.force ~= "1" then
  print("ХОЛСТ УЖЕ ЕСТЬ, НЕ ТРОГАЮ: " .. out)
  return
end

local W, H = 640, 360
local SLICE = Rectangle(40, 40, 240, 320)
local BOX = { 230, 230, 548, 327 }
local PLATE = { 243, 207, 367, 243 }
local MOODS = { "ухмылка", "скучает", "заинтересован", "в восторге", "удивлён",
  "насмешка", "разочарован", "серьёзен", "задумался", "дуется" }

local rgba = app.pixelColor.rgba
local spr = Sprite(W, H, ColorMode.RGB)
local first = spr.layers[1]

local function canvas()
  return Image(W, H, ColorMode.RGB)
end

local function fill(img, x0, y0, x1, y1, c)
  for y = math.max(y0, 0), math.min(y1, H) - 1 do
    for x = math.max(x0, 0), math.min(x1, W) - 1 do
      img:drawPixel(x, y, c)
    end
  end
end

local function frame(img, x0, y0, x1, y1, c, dash)
  for x = x0, x1 - 1 do
    if dash == nil or (x // dash) % 2 == 0 then
      if y0 >= 0 and y0 < H then img:drawPixel(x, y0, c) end
      if y1 - 1 >= 0 and y1 - 1 < H then img:drawPixel(x, y1 - 1, c) end
    end
  end
  for y = y0, y1 - 1 do
    if dash == nil or (y // dash) % 2 == 0 then
      if x0 >= 0 and x0 < W then img:drawPixel(x0, y, c) end
      if x1 - 1 >= 0 and x1 - 1 < W then img:drawPixel(x1 - 1, y, c) end
    end
  end
end

local function ellipse(img, cx, cy, rx, ry, c)
  for y = cy - ry, cy + ry do
    for x = cx - rx, cx + rx do
      local dx, dy = (x - cx) / rx, (y - cy) / ry
      if dx * dx + dy * dy <= 1.0 and x >= 0 and x < W and y >= 0 and y < H then
        img:drawPixel(x, y, c)
      end
    end
  end
end

local function reference(name, note)
  app.command.NewLayer{ name = name, reference = true }
  local layer = app.activeLayer
  layer.parent = spr
  layer.data = note
  return layer
end

local function plain(name, note, parent)
  local layer = spr:newLayer()
  layer.name = name
  layer.data = note
  if parent ~= nil then layer.parent = parent end
  return layer
end

-- Фон: её снимок игры, чтобы видеть портрет на настоящем острове.
local bg = reference("ОСТРОВ — фон для пробы",
  "Снимок игры, только для глаза: в игру не идёт. Можно заменить своим снимком.")
if p.bg ~= nil and p.bg ~= "" and app.fs.isFile(p.bg) then
  spr:newCel(bg, 1, Image{ fromFile = p.bg }, Point(0, 0))
end

-- Окно разговора по раскладке Hades: плашка с именем, под ней окно текста.
local box = reference("ОКНО РАЗГОВОРА — как в Hades",
  "Где встанут имя и текст. Портрет может заходить на край окна, как щит Афины; текст начинается правее.")
local bi = canvas()
fill(bi, BOX[1], BOX[2], BOX[3], BOX[4], rgba(15, 20, 18, 209))
frame(bi, BOX[1], BOX[2], BOX[3], BOX[4], rgba(96, 118, 100, 255))
fill(bi, PLATE[1], PLATE[2], PLATE[3], PLATE[4], rgba(30, 38, 34, 236))
frame(bi, PLATE[1], PLATE[2], PLATE[3], PLATE[4], rgba(150, 170, 140, 255))
fill(bi, 262, 215, 348, 226, rgba(184, 235, 140, 255))
fill(bi, 272, 231, 338, 235, rgba(200, 120, 100, 200))
for i, right in ipairs({ 530, 524, 410 }) do
  local y = 262 + (i - 1) * 11
  fill(bi, 255, y, right, y + 5, rgba(214, 214, 204, 190))
end
spr:newCel(box, 1, bi, Point(0, 0))

-- Мерка роста: так крупно стоит человек в Hades (Афина). Не облик — только величина.
local size = reference("МЕРКА РОСТА — человек в Hades",
  "Серая фигура — величина героя Hades на таком экране. Облик кота-подсолнуха свой; можно спрятать.")
local si = canvas()
local grey = rgba(200, 200, 200, 255)
ellipse(si, 156, 150, 18, 24, grey)
fill(si, 148, 170, 165, 192, grey)
for y = 192, H - 1 do
  local half = math.min(60 + (y - 192) // 6, 72)
  fill(si, 156 - half, y, 156 + half, y + 1, grey)
end
spr:newCel(size, 1, si, Point(0, 0))
size.opacity = 70

-- Где рисовать.
local cat = spr:newGroup()
cat.name = "КОТ-ПОДСОЛНУХ — рисовать здесь"
cat.data = "Всё, что в этой группе, пойдёт в игру. Слои — подсказка, их можно переименовать, слить и добавить."
local back = plain("Сзади: хвост, задние лепестки",
  "Что за спиной. Отдельным слоем — чтобы потом шевелить.", cat)
local body = plain("Тело", "Нарисованное здесь будет во всех настроениях.", cat)
local head = plain("Голова", "Голова без лица: лицо — в «Настроениях».", cat)
local moods = spr:newGroup()
moods.name = "Настроения — по слою на каждое"
moods.data = "Видно одно настроение за раз: включай глазом то, которое рисуешь. Список можно резать и дополнять."
moods.parent = cat
local moodLayers = {}
for i = #MOODS, 1, -1 do
  local m = plain(MOODS[i], "Лицо и всё, что меняется в этом настроении (уши, лапы, лепестки).", moods)
  m.isVisible = (i == 1)
  moodLayers[i] = m
end
local front = plain("Спереди: лапы, передние лепестки",
  "Что перед телом. Отдельным слоем — чтобы потом шевелить.", cat)
local sketch = plain("Набросок", "Карандаш. В игру не пойдёт.", cat)
sketch.opacity = 128

-- Мерки поверх всего: рамка портрета и край окна разговора пунктиром.
local marks = reference("МЕРКИ — пунктир",
  "Жёлтое — рамка портрета (низ рамки = низ экрана). Голубое — где начинается окно разговора: лицо держать выше и левее.")
local mi = canvas()
frame(mi, SLICE.x, SLICE.y, SLICE.x + SLICE.width, SLICE.y + SLICE.height,
  rgba(255, 214, 64, 255), 3)
frame(mi, PLATE[1], PLATE[2], PLATE[3], PLATE[4], rgba(120, 220, 255, 255), 2)
frame(mi, BOX[1], BOX[2], BOX[3], BOX[4], rgba(120, 220, 255, 255), 2)
spr:newCel(marks, 1, mi, Point(0, 0))

local slice = spr:newSlice(SLICE)
slice.name = "портрет"
slice.color = Color{ r = 255, g = 214, b = 64 }

spr:deleteLayer(first)

-- Порядок снизу вверх: фон, окно, мерка роста, рисунок, пунктир.
bg.stackIndex = 1
box.stackIndex = 2
size.stackIndex = 3
cat.stackIndex = 4
marks.stackIndex = 5
back.stackIndex = 1
body.stackIndex = 2
head.stackIndex = 3
moods.stackIndex = 4
front.stackIndex = 5
sketch.stackIndex = 6
for i = 1, #MOODS do
  moodLayers[i].stackIndex = #MOODS + 1 - i
end

for _, layer in ipairs({ bg, box, size, marks }) do
  layer.isEditable = false
end
app.activeLayer = moodLayers[1]

for i, l in ipairs(spr.layers) do
  print(i, l.name, l.isReference and "подсказка" or "")
  if l.isGroup then
    for j, c in ipairs(l.layers) do print("", j, c.name) end
  end
end
spr:saveAs(out)
print("ХОЛСТ: " .. out)

-- Схема для глаза: всё видимое, подсказки включительно.
if p.preview ~= nil and p.preview ~= "" then
  local flat = canvas()
  flat:clear(rgba(0, 0, 0, 255))
  local function draw(layers, alpha)
    for _, layer in ipairs(layers) do
      if layer.isVisible then
        local a = alpha * (layer.opacity or 255) // 255
        if layer.isGroup then
          draw(layer.layers, a)
        else
          local cel = layer:cel(1)
          if cel ~= nil then flat:drawImage(cel.image, cel.position, a) end
        end
      end
    end
  end
  draw(spr.layers, 255)
  flat:saveAs(p.preview)
  print("СХЕМА: " .. p.preview)
end
