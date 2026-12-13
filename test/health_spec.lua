local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each = t.describe, t.it, t.before_each
local ok = t.ok

local NOTES_DIR = "/tmp/memo-health-notes"

describe("health", function()
	before_each(function()
		helpers.restart(n)
	end)

	---Runs `:checkhealth memo` against `notes_dir` and returns its report. The
	---plugin is sourced at startup, so the config is refreshed afterwards.
	---@param notes_dir string
	---@return string
	local function checkhealth(notes_dir)
		n.exec_lua(function(...)
			vim.g.memo_notes_dir = ...
			require("memo.config").setup()
		end, notes_dir)

		n.exec_lua([[ vim.cmd("checkhealth memo") ]])

		return n.exec_lua([[return  table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n") ]])
	end

	---Puts a fake `memo` that prints `version` at the front of the child PATH.
	---@param version string
	local function fake_memo(version)
		local bin_dir = "/tmp/memo-health-fakebin"
		helpers.write_fake_binary(bin_dir, "memo", version)
		n.exec_lua([[ vim.env.PATH = ... .. ":" .. vim.env.PATH ]], bin_dir)
	end

	it("reports a healthy install", function()
		vim.fn.mkdir(NOTES_DIR, "p")

		local report = checkhealth(NOTES_DIR)

		ok(report:find("OK gpg binary is installed", 1, true) ~= nil)
		ok(report:find("OK memo v", 1, true) ~= nil)
		ok(report:find("OK Notes directory exists: " .. NOTES_DIR, 1, true) ~= nil)
	end)

	it("warns when the notes directory is missing", function()
		local missing = NOTES_DIR .. "-missing"

		local report = checkhealth(missing)

		ok(report:find("Notes directory not found: " .. missing, 1, true) ~= nil)
	end)

	it("reports when the memo version command fails", function()
		local bin_dir = "/tmp/memo-health-failingbin"
		local memo = vim.fs.joinpath(bin_dir, "memo")
		vim.fn.mkdir(bin_dir, "p")
		vim.fn.writefile({ "#!/bin/sh", "echo version failed >&2", "exit 1" }, memo)
		vim.fn.system({ "chmod", "+x", memo })
		n.exec_lua([[ vim.env.PATH = ... .. ":" .. vim.env.PATH ]], bin_dir)

		local report = checkhealth(NOTES_DIR)

		ok(report:find("memo version command failed (exit code 1): version failed", 1, true) ~= nil)
	end)

	it("warns on a malformed memo version", function()
		fake_memo("not-a-version")

		vim.fn.mkdir(NOTES_DIR, "p")

		local report = checkhealth(NOTES_DIR)

		ok(report:find("could not parse memo version", 1, true) ~= nil)
	end)
end)
