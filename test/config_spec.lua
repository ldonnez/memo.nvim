local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each = t.describe, t.it, t.before_each
local eq = t.eq
local ok = t.ok

local function setup_child()
	helpers.restart(n)
end

describe("config", function()
	describe("notes_dir", function()
		before_each(function()
			setup_child()
		end)

		it("defaults to the home notes dir", function()
			local result = n.exec_lua("return require('memo.config').notes_dir")

			eq(vim.fn.expand("~/notes"), result)
		end)

		it("uses vim.g.memo_notes_dir when set", function()
			n.exec_lua(function(...)
				vim.g.memo_notes_dir = "/tmp/memo-custom-notes"
				require("memo.config").setup()
			end)

			local result = n.exec_lua("return require('memo.config').notes_dir")

			eq("/tmp/memo-custom-notes", result)
		end)

		it("expands a home-relative notes dir", function()
			n.exec_lua(function(...)
				vim.g.memo_notes_dir = "~/memo-custom-notes"
				require("memo.config").setup()
			end)

			eq(vim.fn.expand("~/memo-custom-notes"), n.exec_lua("return require('memo.config').notes_dir"))
		end)

		it("drops a trailing separator from the notes dir", function()
			n.exec_lua(function(...)
				vim.g.memo_notes_dir = "/tmp/memo-custom-notes/"
				require("memo.config").setup()
			end)

			eq("/tmp/memo-custom-notes", n.exec_lua("return require('memo.config').notes_dir"))
		end)
	end)

	describe("archive_dir", function()
		before_each(function()
			setup_child()
		end)

		it("defaults to nil", function()
			ok(n.exec_lua("return require('memo.config').archive_dir == nil") == true)
		end)

		it("uses vim.g.memo_archive_dir when set", function()
			n.exec_lua(function(...)
				vim.g.memo_archive_dir = "archive"
				require("memo.config").setup()
			end)

			eq("archive", n.exec_lua("return require('memo.config').archive_dir"))
		end)
	end)

	describe("scratch_dir", function()
		before_each(function()
			setup_child()
		end)

		it("defaults to the nvim data dir", function()
			local result = n.exec_lua("return require('memo.config').scratch_dir")

			eq(vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "memo-scratch"), result)
		end)

		it("uses vim.g.memo_scratch_dir when set", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = "/tmp/memo-scratch"
				require("memo.config").setup()
			end)

			local result = n.exec_lua("return require('memo.config').scratch_dir")

			eq("/tmp/memo-scratch", result)
		end)

		it("expands a home-relative scratch dir", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = "~/memo-scratch-custom"
				require("memo.config").setup()
			end)

			eq(vim.fn.expand("~/memo-scratch-custom"), n.exec_lua("return require('memo.config').scratch_dir"))
		end)

		it("drops a trailing separator from the scratch dir", function()
			n.exec_lua(function(...)
				vim.g.memo_scratch_dir = "/tmp/memo-scratch/"
				require("memo.config").setup()
			end)

			eq("/tmp/memo-scratch", n.exec_lua("return require('memo.config').scratch_dir"))
		end)
	end)

	describe("refile_target", function()
		before_each(function()
			setup_child()
		end)

		it("defaults to the inbox", function()
			local result = n.exec_lua("return require('memo.config').refile_target")

			eq("inbox.md.asc", result)
		end)

		it("uses vim.g.memo_default_refile_target when set", function()
			n.exec_lua(function(...)
				vim.g.memo_default_refile_target = "quick/inbox.asc"
				require("memo.config").setup()
			end)

			local result = n.exec_lua("return require('memo.config').refile_target")

			eq("quick/inbox.asc", result)
		end)
	end)

	describe("extension", function()
		before_each(function()
			setup_child()
		end)

		it("defaults to asc", function()
			local result = n.exec_lua("return require('memo.config').extension")

			eq("asc", result)
		end)

		it("uses vim.g.memo_extension when set", function()
			n.exec_lua(function(...)
				vim.g.memo_extension = "gpg"
				require("memo.config").setup()
			end)

			local result = n.exec_lua("return require('memo.config').extension")

			eq("gpg", result)
		end)
	end)

	describe("supported_extensions", function()
		before_each(function()
			setup_child()
		end)

		it("reads both asc and gpg notes", function()
			local result = n.exec_lua("return require('memo.config').supported_extensions")

			eq({ "asc", "gpg" }, result)
		end)

		it("reads the extension new notes are written with", function()
			n.exec_lua(function(...)
				vim.g.memo_extension = "pgp"
				require("memo.config").setup()
			end)

			local result = n.exec_lua("return require('memo.config').supported_extensions")

			eq({ "asc", "gpg", "pgp" }, result)
		end)

		it("does not repeat an extension it already reads", function()
			n.exec_lua(function(...)
				vim.g.memo_extension = "gpg"
				require("memo.config").setup()
			end)

			local result = n.exec_lua("return require('memo.config').supported_extensions")

			eq({ "asc", "gpg" }, result)
		end)
	end)

	describe("ignore_patterns", function()
		before_each(function()
			setup_child()
		end)

		it("contains default ignore patterns", function()
			local result = n.exec_lua("return require('memo.config').ignore_patterns")

			eq({
				"**/.git/**",
				"**/.githooks/**",
				"**/.gitignore",
				"**/.gitattributes",
				"**/.gitmodules",
				"**/.ignore",
			}, result)
		end)

		it("merges vim.g.memo_ignore_patterns with defaults", function()
			n.exec_lua(function(...)
				vim.g.memo_ignore_patterns = {
					"**/.env",
					"**/tmp/**",
				}
				require("memo.config").setup()
			end)

			local result = n.exec_lua("return require('memo.config').ignore_patterns")

			eq({
				"**/.git/**",
				"**/.githooks/**",
				"**/.gitignore",
				"**/.gitattributes",
				"**/.gitmodules",
				"**/.ignore",
				"**/.env",
				"**/tmp/**",
			}, result)
		end)
	end)
end)
