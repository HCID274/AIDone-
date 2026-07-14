-- 这个模块负责渲染 AI 完成提醒卡片，并且只应由 Hammerspoon 的最小加载器调用。
require("hs.ipc")
hs.autoLaunch(true)
hs.dockIcon(false)

-- 这些尺寸常量控制顶部卡片的固定宽高、间距、顶部安全距离与队列上限。
local CARD_WIDTH, CARD_HEIGHT = 520, 142
local CARD_GAP, TOP_MARGIN = 10, 14
local MAX_CARD_COUNT = 6

-- 这个活动卡片数组按到达顺序保存画布对象与来源信息。
local active_cards = {}
-- 这个递增编号为每张卡片提供稳定的关闭目标。
local next_card_id = 0

-- 这个来源颜色表为不同 AI 工具提供易于识别的边框和强调条颜色。
local source_colors = {
    ["Codex"] = { red = 0.30, green = 0.78, blue = 0.55, alpha = 1 },
    ["Claude"] = { red = 0.96, green = 0.58, blue = 0.25, alpha = 1 },
}

-- 这个跳转目标表按优先级列出用户点击卡片后应激活的应用名称。
local focus_targets = {
    ["Codex"] = { "Codex++", "Codex", "ChatGPT" },
    ["Claude"] = { "Claude" },
}

-- 这个函数通过精确应用名查找正在运行的程序，避免模糊匹配后台辅助进程。
local function get_exact_app(application_name)
    for _, running_application in ipairs(hs.application.runningApplications()) do
        if running_application:name() == application_name then
            return running_application
        end
    end
    return nil
end

-- 这个函数优先激活已运行应用，并在必要时按顺序启动目标应用。
local function focus_source_app(source_name)
    local target_names = focus_targets[source_name]
    if not target_names then
        return
    end
    for _, target_name in ipairs(target_names) do
        local target_application = get_exact_app(target_name)
        if target_application then
            target_application:activate(true)
            return
        end
    end
    for _, target_name in ipairs(target_names) do
        if hs.application.launchOrFocus(target_name) then
            return
        end
    end
end

-- 这个函数根据主屏幕可用区域将所有未关闭卡片从上至下重新排列。
local function reflow_cards()
    local main_screen = hs.screen.mainScreen()
    local screen_frame, full_screen_frame = main_screen:frame(), main_screen:fullFrame()
    local card_x = screen_frame.x + (screen_frame.w - CARD_WIDTH) / 2
    -- 这个刘海保护距离在菜单栏自动隐藏时保留额外空间。
    local top_guard = (screen_frame.y == full_screen_frame.y) and 44 or TOP_MARGIN
    local card_y = screen_frame.y + top_guard
    for _, card in ipairs(active_cards) do
        card.canvas:frame({ x = card_x, y = card_y, w = CARD_WIDTH, h = CARD_HEIGHT })
        card_y = card_y + CARD_HEIGHT + CARD_GAP
    end
end

-- 这个函数删除指定编号的卡片，并重新计算剩余卡片的位置。
local function dismiss_card(card_id)
    for index, card in ipairs(active_cards) do
        if card.id == card_id then
            card.canvas:delete(0.15)
            table.remove(active_cards, index)
            break
        end
    end
    reflow_cards()
end

-- 这个全局函数由 hs CLI 调用，并把一张新提醒压入顶部卡片队列。
function agentNotify(source_name, conversation_title, message_body)
    next_card_id = next_card_id + 1
    local card_id = next_card_id
    local accent_color = source_colors[source_name] or { red = 0.55, green = 0.60, blue = 0.95, alpha = 1 }
    local card_canvas = hs.canvas.new({ x = 0, y = 0, w = CARD_WIDTH, h = CARD_HEIGHT })

    card_canvas:appendElements(
        { type = "rectangle", action = "strokeAndFill", id = "card", roundedRectRadii = { xRadius = 14, yRadius = 14 }, fillColor = { red = 0.09, green = 0.09, blue = 0.11, alpha = 0.97 }, strokeColor = accent_color, strokeWidth = 1.5, trackMouseDown = true },
        { type = "rectangle", action = "fill", frame = { x = 12, y = 16, w = 5, h = CARD_HEIGHT - 32 }, roundedRectRadii = { xRadius = 2.5, yRadius = 2.5 }, fillColor = accent_color },
        { type = "text", frame = { x = 28, y = 11, w = CARD_WIDTH - 130, h = 17 }, text = string.format("%s · %s 完成 · 点击打开", source_name, os.date("%H:%M")), textSize = 12, textColor = accent_color },
        { type = "circle", id = "close", center = { x = CARD_WIDTH - 30, y = 28 }, radius = 16, action = "fill", fillColor = { white = 1, alpha = 0.14 }, trackMouseDown = true },
        { type = "text", id = "closeMark", frame = { x = CARD_WIDTH - 46, y = 17, w = 32, h = 24 }, text = "✕", textSize = 17, textAlignment = "center", textColor = { white = 1, alpha = 0.85 }, trackMouseDown = true },
        { type = "text", frame = { x = 28, y = 30, w = CARD_WIDTH - 76, h = 26 }, text = conversation_title or "", textSize = 17, textFont = "PingFangSC-Semibold", textLineBreak = "truncateTail", textColor = { white = 1, alpha = 1 } },
        { type = "text", frame = { x = 28, y = 60, w = CARD_WIDTH - 56, h = 70 }, text = message_body or "", textSize = 14, textFont = "PingFangSC-Regular", textLineBreak = "wordWrap", textColor = { white = 1, alpha = 0.72 } }
    )
    card_canvas:level(hs.canvas.windowLevels.screenSaver)
    card_canvas:behaviorAsLabels({ "canJoinAllSpaces", "stationary" })
    card_canvas:canvasMouseEvents(true, false, false, false)
    -- 这个回调让关闭按钮只关闭卡片，其余区域同时关闭卡片并返回对应 AI 应用。
    card_canvas:mouseCallback(function(_, message_name, element_id)
        if message_name ~= "mouseDown" then
            return
        end
        dismiss_card(card_id)
        if element_id ~= "close" and element_id ~= "closeMark" then
            focus_source_app(source_name)
        end
    end)

    table.insert(active_cards, { id = card_id, canvas = card_canvas, source = source_name })
    if #active_cards > MAX_CARD_COUNT then
        active_cards[1].canvas:delete(0.15)
        table.remove(active_cards, 1)
    end
    reflow_cards()
    card_canvas:show(0.15)
end

-- 这个元素编号对应 appendElements 中的标题文本；调整元素顺序时必须同步修改。
local TITLE_ELEMENT_INDEX = 6

-- 这个全局函数更新最近一张指定来源卡片的标题，供 Codex 异步标题回合使用。
function agentUpdateTitle(source_name, updated_title)
    for index = #active_cards, 1, -1 do
        if active_cards[index].source == source_name then
            active_cards[index].canvas:elementAttribute(TITLE_ELEMENT_INDEX, "text", updated_title)
            return true
        end
    end
    return false
end

-- 这个全局函数返回当前屏幕上的卡片数量，供诊断脚本读取。
function agentCardCount()
    return #active_cards
end

-- 这个全局函数返回最近一张指定来源卡片的标题，供安装验证和故障排查读取。
function agentLatestTitle(source_name)
    for index = #active_cards, 1, -1 do
        if active_cards[index].source == source_name then
            return active_cards[index].canvas:elementAttribute(TITLE_ELEMENT_INDEX, "text")
        end
    end
    return nil
end

print("Agent 提醒卡片系统已经加载。")
