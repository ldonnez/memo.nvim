local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each = t.describe, t.it, t.before_each
local eq = t.eq
local ok = t.ok

describe("sync", function()
	before_each(function()
		helpers.restart(n)
	end)

	---Replaces `vim.system` so the sync outcome is controlled without the CLI.
	---@param code integer
	local function stub_exit_code(code)
		n.exec_lua(function(...)
			local exit_code = ...
			vim.system = function()
				return {
					wait = function()
						return { code = exit_code }
					end,
				}
			end
		end, code)
	end

	it("returns true and reports completion when the sync succeeds", function()
		stub_exit_code(0)

		ok(n.exec_lua([[return  require("memo.sync").sync_git() ]]) == true)
		eq("Sync complete: git", n.exec_capture("messages"))
	end)

	it("returns false and reports an error when the sync fails", function()
		stub_exit_code(1)

		ok(not n.exec_lua([[return  require("memo.sync").sync_git() ]]))
		eq("Something went wrong syncing git", n.exec_capture("messages"))
	end)
end)
