local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each = t.describe, t.it, t.before_each
local eq = t.eq
local ok = t.ok

describe("selection", function()
	before_each(function()
		helpers.restart(n)
		n.exec_lua(function(...)
			vim.api.nvim_buf_set_lines(0, 0, -1, false, { "alpha beta gamma", "delta epsilon" })
		end)
	end)

	it("returns nil when not in visual mode", function()
		n.command("normal! gg")
		local result = n.exec_lua("return require('memo.selection').resolve() == nil")
		ok(result)
	end)

	it("returns nil for a blockwise selection", function()
		n.exec_lua(function(...)
			vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<C-v>", true, false, true), "nx", false)
		end)

		eq(vim.NIL, n.exec_lua("return require('memo.selection').resolve()"))
	end)

	it("returns the charwise selection", function()
		n.command("normal! gg")
		n.api.nvim_win_set_cursor(0, { 1, 6 })
		n.command("normal! v")
		n.api.nvim_win_set_cursor(0, { 1, 9 })

		local lines = n.exec_lua("return require('memo.selection').resolve()")
		eq({ "beta" }, lines)
	end)

	it("returns the multi-line visual selection", function()
		n.command("normal! gg")
		n.exec_lua("vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'alpha', 'beta', 'gamma', 'delta' })")
		n.api.nvim_win_set_cursor(0, { 2, 0 })
		n.command("normal! V")
		n.api.nvim_win_set_cursor(0, { 3, 4 })

		local lines = n.exec_lua("return require('memo.selection').resolve()")
		eq({ "beta", "gamma" }, lines)
	end)

	it("returns whole lines when a linewise selection ends at a line start", function()
		n.exec_lua("vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'alpha', 'beta', 'gamma', 'delta' })")
		n.command("normal! gg")
		n.api.nvim_win_set_cursor(0, { 2, 0 })
		n.command("normal! V")
		n.api.nvim_win_set_cursor(0, { 3, 0 })

		local lines = n.exec_lua("return require('memo.selection').resolve()")
		eq({ "beta", "gamma" }, lines)
	end)

	it("reports the active visual selection range", function()
		n.command("normal! gg")
		n.api.nvim_win_set_cursor(0, { 1, 6 })
		n.command("normal! v")
		n.api.nvim_win_set_cursor(0, { 1, 9 })

		local selection = n.exec_lua("return select(2, require('memo.selection').resolve())")
		ok(not selection.linewise)
		eq(1, selection.start[2])
		eq(7, selection.start[3])
		eq(1, selection.finish[2])
		eq(10, selection.finish[3])
	end)

	it("reports the active linewise selection as linewise", function()
		n.exec_lua("vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'alpha', 'beta', 'gamma', 'delta' })")
		n.command("normal! gg")
		n.api.nvim_win_set_cursor(0, { 2, 0 })
		n.command("normal! V")
		n.api.nvim_win_set_cursor(0, { 3, 0 })

		local selection = n.exec_lua("return select(2, require('memo.selection').resolve())")
		ok(selection.linewise)
		eq(2, selection.start[2])
		eq(3, selection.finish[2])
	end)

	it("returns the selection when made backwards", function()
		n.command("normal! gg")
		n.api.nvim_win_set_cursor(0, { 1, 9 })
		n.command("normal! v")
		n.api.nvim_win_set_cursor(0, { 1, 6 })

		local lines = n.exec_lua("return require('memo.selection').resolve()")
		eq({ "beta" }, lines)
	end)

	it("uses the explicit command range instead of visual marks", function()
		n.exec_lua(function(...)
			vim.fn.setpos("'<", { 0, 1, 6, 0 })
			vim.fn.setpos("'>", { 0, 1, 9, 0 })
		end)

		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1, line1 = 2, line2 = 2 })")
		eq({ "delta epsilon" }, lines)
	end)

	it("returns the explicit multi-line command range", function()
		n.exec_lua("vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'alpha', 'beta', 'gamma', 'delta' })")
		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1, line1 = 2, line2 = 3 })")

		eq({ "beta", "gamma" }, lines)
	end)

	it("uses an explicit line range even if visual marks match it", function()
		n.api.nvim_win_set_cursor(0, { 1, 6 })
		n.exec_lua(function(...)
			vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("v3l<Esc>", true, false, true), "xt", false)
		end)

		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1, line1 = 1, line2 = 1 })")
		local selection =
			n.exec_lua("return select(2, require('memo.selection').resolve(0, { range = 1, line1 = 1, line2 = 1 }))")

		eq({ "alpha beta gamma" }, lines)
		ok(selection.linewise)
		eq(1, selection.start[3])
		eq(1, selection.finish[3])
	end)

	it("uses whole lines when a command range overlaps a characterwise selection", function()
		n.api.nvim_win_set_cursor(0, { 1, 6 })
		n.exec_lua(function(...)
			vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("v3l<Esc>", true, false, true), "xt", false)
		end)

		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1, line1 = 1, line2 = 1 })")
		local selection =
			n.exec_lua("return select(2, require('memo.selection').resolve(0, { range = 1, line1 = 1, line2 = 1 }))")

		eq({ "alpha beta gamma" }, lines)
		ok(selection.linewise)
		eq(1, selection.start[3])
		eq(1, selection.finish[3])
	end)

	it("reports an explicit command range as linewise regardless of visual marks", function()
		n.exec_lua(function(...)
			vim.fn.setpos("'<", { 0, 1, 6, 0 })
			vim.fn.setpos("'>", { 0, 1, 9, 0 })
		end)

		local selection =
			n.exec_lua("return select(2, require('memo.selection').resolve(0, { range = 1, line1 = 1, line2 = 1 }))")
		ok(selection.linewise)
		eq(1, selection.start[2])
		eq(1, selection.finish[2])
	end)

	it("reports an explicit multi-line command range as linewise", function()
		local selection =
			n.exec_lua("return select(2, require('memo.selection').resolve(0, { range = 1, line1 = 2, line2 = 3 }))")

		ok(selection.linewise)
		eq(2, selection.start[2])
		eq(3, selection.finish[2])
	end)

	it("falls back to opts.line1 and line2 when the '< and '> marks are not in the buffer", function()
		local other = n.api.nvim_create_buf(false, true)
		n.api.nvim_buf_set_lines(other, 0, -1, false, { "other one", "other two" })
		n.exec_lua(string.format([[vim.fn.setpos("'<", { %d, 1, 1, 0 })]], other))
		n.exec_lua(string.format([[vim.fn.setpos("'>", { %d, 2, 1, 0 })]], other))
		n.exec_lua("vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'x y', 'delta epsilon' })")

		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1, line1 = 2, line2 = 2 })")
		eq({ "delta epsilon" }, lines)
	end)

	it("reports the explicit command range as linewise", function()
		local selection =
			n.exec_lua("return select(2, require('memo.selection').resolve(0, { range = 1, line1 = 1, line2 = 2 }))")

		ok(selection.linewise)
		eq({ 0, 1, 1, 0 }, selection.start)
		eq({ 0, 2, 1, 0 }, selection.finish)
	end)

	it("returns nil when an explicit line range is missing line numbers", function()
		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1 })")

		eq(vim.NIL, lines)
	end)

	it("ignores stale visual marks when an explicit range differs", function()
		n.exec_lua(function(...)
			vim.api.nvim_buf_set_lines(0, 0, -1, false, { "old selection", "range two", "range three", "last" })
			vim.fn.setpos("'<", { 0, 1, 1, 0 })
			vim.fn.setpos("'>", { 0, 1, 4, 0 })
		end)

		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1, line1 = 2, line2 = 3 })")
		local selection =
			n.exec_lua("return select(2, require('memo.selection').resolve(0, { range = 1, line1 = 2, line2 = 3 }))")

		eq({ "range two", "range three" }, lines)
		ok(selection.linewise)
	end)

	it("prefers an explicit line range over an active visual selection", function()
		n.exec_lua(function(...)
			vim.api.nvim_win_set_cursor(0, { 1, 0 })
			vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("vj", true, false, true), "nx", false)
		end)

		local lines = n.exec_lua("return require('memo.selection').resolve(0, { range = 1, line1 = 1, line2 = 2 })")

		eq({ "alpha beta gamma", "delta epsilon" }, lines)
	end)
	it("deletes a charwise selection", function()
		n.exec_lua(function(...)
			require("memo.selection").delete_selection(0, {
				start = { 0, 1, 7, 0 },
				finish = { 0, 1, 10, 0 },
				linewise = false,
			})
		end)

		eq({
			"alpha  gamma",
			"delta epsilon",
		}, n.exec_lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
	end)

	it("deletes a backwards charwise selection", function()
		n.exec_lua(function(...)
			require("memo.selection").delete_selection(0, {
				start = { 0, 1, 10, 0 },
				finish = { 0, 1, 7, 0 },
				linewise = false,
			})
		end)

		eq({
			"alpha  gamma",
			"delta epsilon",
		}, n.exec_lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
	end)

	it("deletes a multi-line charwise selection", function()
		n.exec_lua(function(...)
			require("memo.selection").delete_selection(0, {
				start = { 0, 1, 7, 0 },
				finish = { 0, 2, 5, 0 },
				linewise = false,
			})
		end)

		eq({
			"alpha  epsilon",
		}, n.exec_lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
	end)

	it("deletes multibyte characters as a whole character", function()
		n.exec_lua(function(...)
			vim.api.nvim_buf_set_lines(0, 0, -1, false, { "a🙂bc" })
			require("memo.selection").delete_selection(0, {
				start = { 0, 1, 2, 0 },
				finish = { 0, 1, 2, 0 },
				linewise = false,
			})
		end)

		eq({ "abc" }, n.exec_lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
	end)

	it("deletes a linewise selection", function()
		n.exec_lua(function(...)
			require("memo.selection").delete_selection(0, {
				start = { 0, 1, 1, 0 },
				finish = { 0, 1, 1, 0 },
				linewise = true,
			})
		end)

		eq({
			"delta epsilon",
		}, n.exec_lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
	end)

	it("deletes a backwards linewise selection", function()
		n.exec_lua(function(...)
			require("memo.selection").delete_selection(0, {
				start = { 0, 2, 1, 0 },
				finish = { 0, 1, 1, 0 },
				linewise = true,
			})
		end)

		eq({ "" }, n.exec_lua("return vim.api.nvim_buf_get_lines(0, 0, -1, false)"))
	end)
end)
