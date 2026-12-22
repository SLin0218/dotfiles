---@diagnostic disable: undefined-global
-- 为 macOS 原生菜单栏铺设常驻纯黑背景（位于桌面壁纸之上、原生菜单栏正下方，让 MacBook Pro 刘海始终自然隐藏）
local M = {}

local canvases = {}
local screenWatcher = nil
local caffeinateWatcher = nil

local function clearCanvases()
	for _, c in ipairs(canvases) do
		c:delete()
	end
	canvases = {}
end

function M.refresh()
	clearCanvases()

	for _, screen in ipairs(hs.screen.allScreens()) do
		local full = screen:fullFrame()
		local frame = screen:frame()
		local barHeight = frame.y - full.y

		if barHeight > 0 then
			local targetFrame = {
				x = full.x,
				y = full.y,
				w = full.w,
				h = barHeight,
			}

			local c = hs.canvas.new(targetFrame)

			-- 先设 desktop + 1 再设 frame，避免被 macOS constrainFrameRect 挤到菜单栏下方
			c:level(hs.canvas.windowLevels.desktop + 1)
			c:frame(targetFrame)

			c:appendElements({
				type = "rectangle",
				action = "fill",
				fillColor = { red = 0, green = 0, blue = 0, alpha = 1 },
				frame = { x = 0, y = 0, w = full.w, h = barHeight },
			})

			c:behaviorAsLabels({
				"canJoinAllSpaces",
				"stationary",
				"ignoresCycle",
			})
			c:clickActivating(false)
			c:show()

			table.insert(canvases, c)
		end
	end
end

function M.start()
	M.refresh()

	if not screenWatcher then
		screenWatcher = hs.screen.watcher.new(function()
			hs.timer.doAfter(0.3, M.refresh)
		end)
		screenWatcher:start()
	end

	if not caffeinateWatcher then
		caffeinateWatcher = hs.caffeinate.watcher.new(function(event)
			if
				event == hs.caffeinate.watcher.screensDidWake
				or event == hs.caffeinate.watcher.screensDidUnlock
				or event == hs.caffeinate.watcher.systemDidWake
			then
				hs.timer.doAfter(0.5, M.refresh)
			end
		end)
		caffeinateWatcher:start()
	end
end

function M.stop()
	clearCanvases()
	if screenWatcher then
		screenWatcher:stop()
		screenWatcher = nil
	end
	if caffeinateWatcher then
		caffeinateWatcher:stop()
		caffeinateWatcher = nil
	end
end

return M
