local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each = t.describe, t.it, t.before_each
local eq = t.eq
local ok = t.ok

local NOTES_DIR = "/tmp/memo-picker-notes"

describe("pickers", function()
	before_each(function()
		helpers.restart(n)

		-- The plugin is sourced during startup and caches the config before this
		-- runs, so setup is repeated with the notes dir below.
		n.exec_lua(function(...)
			vim.g.memo_notes_dir = ...
			require("memo.config").setup()
			vim.fn.mkdir(vim.g.memo_notes_dir, "p")
			vim.fn.mkdir(require("memo.config").scratch_dir, "p")
		end, NOTES_DIR)
	end)

	describe("without fzf-lua", function()
		before_each(function()
			n.exec_lua([[ M = require("memo.pickers.fzf_lua") ]])
		end)

		it("does not error when fzf-lua is missing", function()
			n.exec_lua("require('memo.pickers.fzf_lua').files()")
		end)

		it("does not error for the scratch picker when fzf-lua is missing", function()
			n.exec_lua("require('memo.pickers.fzf_lua').scratch_files()")
		end)

		it("loads the previewer module without the optional dependency", function()
			n.exec_lua([[ require("memo.pickers.fzf_gpg_previewer") ]])
		end)
	end)

	describe("with fzf-lua", function()
		before_each(function()
			-- Loaded here, not in the parent hook, so the previewer subclass sees
			-- the dependency while `memo.pickers.fzf_lua` is first required.
			n.exec_lua([[ vim.cmd("set rtp+=.deps/fzf-lua") ]])
			n.exec_lua([[ M = require("memo.pickers.fzf_lua") ]])

			-- fzf-lua checks for an `fzf` executable while normalizing options.
			-- It is only asked for `--version`, so a fake on PATH is enough and
			-- the fzf binary is not a test dependency.
			local bin_dir = "/tmp/memo-picker-fakebin"
			helpers.write_fake_binary(bin_dir, "fzf", "0.60.3")
			n.exec_lua([[ vim.env.PATH = ... .. ":" .. vim.env.PATH ]], bin_dir)
		end)

		---Builds `builder`'s options and resolves them with fzf-lua itself.
		---@param builder string
		---@param opts table?
		local function resolve(builder, opts)
			n.exec_lua(function(...)
				local name, opts_arg = ...
				rawset(
					_G,
					"resolved",
					require("fzf-lua.config").normalize_opts(require("memo.pickers.fzf_lua")[name](opts_arg), "files")
				)
			end, builder, opts)
		end

		it("builds notes picker options fzf-lua accepts", function()
			resolve("files_opts")

			eq(NOTES_DIR, n.exec_lua("return _G.resolved.cwd"))
			ok(not n.exec_lua("return _G.resolved.previewer"))
			eq(300, n.exec_lua("return _G.resolved.winopts.preview.delay"))
		end)

		it("forwards the gpg previewer class when previews are requested", function()
			resolve("files_opts", { previewer = true })

			ok(n.exec_lua(function(...)
				return _G.resolved.previewer.populate_preview_buf
					== require("memo.pickers.fzf_gpg_previewer").populate_preview_buf
			end) == true)
			eq("function", n.exec_lua("return type(_G.resolved.previewer.new)"))
		end)

		it("builds scratch picker options with actions and transforms", function()
			resolve("scratch_files_opts")

			eq(n.exec_lua("return require('memo.config').scratch_dir"), n.exec_lua("return _G.resolved.cwd"))
			ok(n.exec_lua("return _G.resolved.actions['ctrl-x'].reload") == true)
			eq("function", n.exec_lua("return type(_G.resolved.actions['ctrl-x'].fn)"))
			ok(not n.exec_lua("return _G.resolved.multiprocess"))
			eq("function", n.exec_lua("return type(_G.resolved.fn_transform)"))
			eq("function", n.exec_lua("return type(_G.resolved._fmt.from)"))
		end)

		it("deletes scratch entries that have no buffer", function()
			resolve("scratch_files_opts")

			n.exec_lua(function(...)
				local dir = require("memo.config").scratch_dir
				rawset(_G, "scratch_file", dir .. "/scratch-delete-me.md.asc")
				vim.fn.writefile({ "body" }, _G.scratch_file)
				_G.resolved.actions["ctrl-x"].fn({ _G.scratch_file }, _G.resolved)
			end)

			eq(0, n.exec_lua("return vim.fn.filereadable(_G.scratch_file)"))
		end)

		it("deletes scratch entries that have an open buffer", function()
			resolve("scratch_files_opts")

			n.exec_lua(function(...)
				local dir = require("memo.config").scratch_dir
				rawset(_G, "scratch_file", dir .. "/scratch-delete-me.md.asc")
				vim.fn.writefile({ "body" }, _G.scratch_file)
				vim.cmd("edit " .. vim.fn.fnameescape(_G.scratch_file))
				_G.resolved.actions["ctrl-x"].fn({ _G.scratch_file }, _G.resolved)
			end)

			eq(0, n.exec_lua("return vim.fn.filereadable(_G.scratch_file)"))
			eq(0, n.exec_lua("return vim.fn.bufexists(_G.scratch_file)"))
		end)

		it("loads the previewer module with the dependency", function()
			n.exec_lua([[ require("memo.pickers.fzf_gpg_previewer") ]])
		end)
	end)
end)
