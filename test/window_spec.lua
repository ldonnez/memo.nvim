local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each = t.describe, t.it, t.before_each
local eq = t.eq
local ok = t.ok

describe("window", function()
	before_each(function()
		helpers.restart(n)
		-- Load tested plugin
		n.exec_lua([[M = require("memo.window")]])
	end)

	---The screen the defaults are a share of, which is not the size of the
	---current window once a test has opened a split.
	local function screen_size()
		local lines = n.api.nvim_get_option_value("lines", { scope = "global" })
		local columns = n.api.nvim_get_option_value("columns", { scope = "global" })

		return lines, columns
	end

	describe("open", function()
		it("keeps the current window when no config is given", function()
			local win = n.exec_lua([[return  M.open(nil) ]])

			eq(win, n.api.nvim_get_current_win())
			eq(1, #n.api.nvim_list_wins())
		end)

		it("returns the window it opened", function()
			local win = n.exec_lua([[return  M.open({ split = "vsplit" }) ]])

			eq(win, n.api.nvim_get_current_win())
		end)

		it("opens a horizontal split of half the screen by default", function()
			local lines, columns = screen_size()
			local wins = #n.api.nvim_list_wins()

			local win = n.exec_lua([[return  M.open({}) ]])

			eq(wins + 1, #n.api.nvim_list_wins())
			eq(math.floor(lines / 2), n.api.nvim_win_get_height(win))
			eq(columns, n.api.nvim_win_get_width(win))
		end)

		it("opens a vertical split of half the screen width by default", function()
			local _, columns = screen_size()

			local win = n.exec_lua([[return  M.open({ split = "vsplit" }) ]])

			eq(math.floor(columns / 2), n.api.nvim_win_get_width(win))
		end)

		it("takes the given share of the screen", function()
			local lines = screen_size()

			local win = n.exec_lua([[return  M.open({ size = 0.25 }) ]])

			eq(math.floor(lines / 4), n.api.nvim_win_get_height(win))
		end)

		it("falls back to the default share for a size of 0 or less", function()
			local lines = screen_size()

			local win = n.exec_lua([[return  M.open({ size = 0 }) ]])

			eq(math.floor(lines / 2), n.api.nvim_win_get_height(win))
		end)

		it("never opens a window bigger than the screen", function()
			local lines = screen_size()

			local win = n.exec_lua([[return  M.open({ size = 3 }) ]])

			-- The window it split from keeps a row, so a full share cannot be
			-- reached exactly.
			ok(n.api.nvim_win_get_height(win) >= math.floor(lines / 2))
			ok(n.api.nvim_win_get_height(win) <= lines)
		end)

		it("opens the window at the given position", function()
			-- Positions are zero based, so the top row is 0.
			local top = n.exec_lua([[return  M.open({ position = "topleft" }) ]])
			eq(0, n.api.nvim_win_get_position(top)[1])

			local bottom = n.exec_lua([[return  M.open({ position = "botright" }) ]])
			ok(n.api.nvim_win_get_position(bottom)[1] > 0)
		end)

		it("opens a tab", function()
			local tabs = n.exec_lua([[return  #vim.api.nvim_list_tabpages() ]])

			n.exec_lua([[return  M.open({ split = "tab" }) ]])

			eq(tabs + 1, n.exec_lua([[return  #vim.api.nvim_list_tabpages() ]]))
		end)

		it("ignores the size for a tab", function()
			local _, columns = screen_size()

			local win = n.exec_lua([[return  M.open({ split = "tab", size = 0.25 }) ]])

			eq(columns, n.api.nvim_win_get_width(win))
		end)

		it("opens the tab after the current one whatever the position", function()
			local win = n.exec_lua([[return  M.open({ split = "tab", position = "topleft" }) ]])
			local tab = n.api.nvim_win_get_tabpage(win)

			eq(2, n.api.nvim_tabpage_get_number(tab))
		end)

		it("ignores an unknown split instead of running it as Ex commands", function()
			local wins = #n.api.nvim_list_wins()

			n.exec_lua([[return  M.open({ split = "split | let g:injected = 1" }) ]])

			eq(wins + 1, #n.api.nvim_list_wins())
			ok(n.exec_lua("return vim.g.injected == nil") == true)
		end)

		it("ignores an unknown position instead of running it as Ex commands", function()
			n.exec_lua([[return  M.open({ position = "botright | let g:injected = 1" }) ]])

			ok(n.exec_lua("return vim.g.injected == nil") == true)
		end)
	end)
end)
