local helpers = require("test.helpers")
local t = require("test.testutil")
local n = require("test.functional.testnvim")()
local describe, it, before_each, after_each = t.describe, t.it, t.before_each, t.after_each
local eq = t.eq
local ok = t.ok

local NOTES_DIR = "/tmp/memo-fzf-gpg-previewer-notes"

local ARMORED_NOTE = table.concat({
	"-----BEGIN PGP MESSAGE-----",
	"ciphertext",
	"-----END PGP MESSAGE-----",
}, "\n") .. "\n"

describe("fzf_gpg_previewer", function()
	before_each(function()
		helpers.restart(n)

		n.exec_lua(function(...)
			vim.fn.delete(..., "rf")
			vim.g.memo_notes_dir = ...
			require("memo.config").setup()
			vim.fn.mkdir(vim.g.memo_notes_dir, "p")

			-- The previewer is optional: load fzf-lua before the module so the
			-- subclass is built from the installed dependency.
			vim.cmd("set rtp+=.deps/fzf-lua")
			rawset(_G, "builtin", require("fzf-lua.previewer.builtin"))
			rawset(_G, "Previewer", require("memo.pickers.fzf_gpg_previewer"))
		end, NOTES_DIR)
	end)

	after_each(function()
		vim.fn.delete(NOTES_DIR, "rf")
	end)

	---Creates a previewer while keeping the real fzf-lua methods that do not
	---need a live preview window. The window-facing methods are recorded so
	---tests can inspect the buffer the previewer picked.
	---@param opts? table
	local function new_previewer(opts)
		n.exec_lua(function(...)
			rawset(_G, "previewer", _G.Previewer({}, ...))
			_G.previewer.get_tmp_buffer = function()
				if not _G.tmpbuf or not vim.api.nvim_buf_is_valid(_G.tmpbuf) then
					rawset(_G, "tmpbuf", vim.api.nvim_create_buf(false, true))
				end
				return _G.tmpbuf
			end
			_G.previewer.set_preview_buf = function(_, buf)
				rawset(_G, "shown_buf", buf)
			end
			_G.previewer.preview_buf_post = function(_, entry)
				rawset(_G, "posted_entry", entry)
				rawset(_G, "posted", true)
			end
		end, opts or vim.empty_dict())
	end

	---@param name string
	---@param content? string
	---@return string
	local function write_note(name, content)
		local path = NOTES_DIR .. "/" .. name

		helpers.write_file(path, content or ARMORED_NOTE)

		return path
	end

	describe("fzf-lua API compatibility", function()
		it("subclasses the builtin buffer/file previewer", function()
			eq("table", n.exec_lua("return type(_G.builtin.buffer_or_file)"))
			ok(n.exec_lua("return _G.Previewer.super == _G.builtin.buffer_or_file") == true)
			ok(n.exec_lua("return Previewer ~= _G.builtin.buffer_or_file") == true)
			eq("function", n.exec_lua("return type(_G.Previewer.new)"))
		end)

		it("still provides every builtin method the previewer calls", function()
			n.exec_lua(function(...)
				local names = ...
				rawset(_G, "missing", {})

				for _, name in ipairs(names) do
					if type(_G.Previewer[name]) ~= "function" then
						_G.missing[#_G.missing + 1] = name
					end
				end
			end, {
				"new",
				"populate_preview_buf",
				"entry_to_file",
				"get_tmp_buffer",
				"set_preview_buf",
				"preview_buf_post",
				"_stop_preview_job",
				"_apply_cached_preview",
				"stop_ueberzug",
			})

			eq({}, n.exec_lua("return _G.missing"))
		end)

		it("constructs through the builtin constructor and cache", function()
			new_previewer({ cwd = NOTES_DIR })

			eq("builtin", n.exec_lua("return previewer.type"))
			eq(NOTES_DIR, n.exec_lua("return previewer.opts.cwd"))
			eq("table", n.exec_lua("return type(previewer.bcache)"))
			eq("function", n.exec_lua("return type(previewer.bcache.check)"))
		end)

		it("resolves entries with fzf-lua's path API", function()
			local path = NOTES_DIR .. "/note.md.gpg"

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua([[ _G.entry = _G.previewer:entry_to_file(...) ]], path)

			eq(path, n.exec_lua("return _G.entry.path"))
		end)
	end)

	describe("populate_preview_buf", function()
		it("decrypts an armored note into the preview buffer", function()
			local path = write_note("secret.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.crypto").decrypt_to_buffer = function(_, bufnr, on_exit)
					vim.bo[bufnr].modifiable = true
					vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "decrypted body" })
					vim.schedule(function()
						on_exit({ code = 0, signal = 0 }, nil)
					end)

					return {
						close = function()
							rawset(_G, "killed", true)
						end,
					}
				end

				_G.previewer:populate_preview_buf(path_arg)
			end, path)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return _G.posted == true") == true)
			end)

			eq({ "decrypted body" }, n.exec_lua("return vim.api.nvim_buf_get_lines(_G.tmpbuf, 0, -1, false)"))
			eq(path, n.exec_lua("return _G.previewer._last_entry"))
			ok(n.exec_lua("return _G.previewer.stop_job == nil") == true)
			eq("markdown", n.exec_lua("return _G.posted_entry.filetype"))
			eq("string", n.exec_lua("return type(_G.posted_entry.tick)"))
		end)

		it("shows the decryption error in the preview buffer", function()
			local path = write_note("secret.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.crypto").decrypt_to_buffer = function(_, _, on_exit)
					vim.schedule(function()
						on_exit(nil, "GPG: incorrect passphrase")
					end)

					return { close = function() end }
				end

				_G.previewer:populate_preview_buf(path_arg)
			end, path)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return _G.previewer.stop_job == nil") == true)
			end)

			eq(
				{ "GPG: incorrect passphrase" },
				n.exec_lua("return vim.api.nvim_buf_get_lines(_G.tmpbuf, 0, -1, false)")
			)
			ok(not n.exec_lua("return _G.posted == true"))
		end)

		it("shows a multiline decryption error in the preview buffer", function()
			local path = write_note("secret.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.crypto").decrypt_to_buffer = function(_, _, on_exit)
					vim.schedule(function()
						on_exit(nil, "GPG: incorrect passphrase\nGPG: decryption failed")
					end)

					return { close = function() end }
				end

				_G.previewer:populate_preview_buf(path_arg)
			end, path)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return _G.previewer.stop_job == nil") == true)
			end)

			eq(
				{ "GPG: incorrect passphrase", "GPG: decryption failed" },
				n.exec_lua("return vim.api.nvim_buf_get_lines(_G.tmpbuf, 0, -1, false)")
			)
		end)

		it("shows a placeholder while decryption is in flight", function()
			local path = write_note("pending.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.crypto").decrypt_to_buffer = function()
					return {
						close = function()
							rawset(_G, "killed", true)
						end,
					}
				end

				_G.previewer:populate_preview_buf(path_arg)
			end, path)

			eq({ "Decrypting..." }, n.exec_lua("return vim.api.nvim_buf_get_lines(_G.tmpbuf, 0, -1, false)"))
			ok(n.exec_lua("return _G.shown_buf == _G.tmpbuf") == true)
			eq("function", n.exec_lua("return type(_G.previewer.stop_job)"))
		end)

		it("kills the decrypt job when the preview buffer is wiped", function()
			local path = write_note("pending.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				require("memo.crypto").decrypt_to_buffer = function()
					return {
						close = function()
							rawset(_G, "killed", true)
						end,
					}
				end

				_G.previewer:populate_preview_buf(path_arg)
				vim.api.nvim_buf_delete(_G.tmpbuf, { force = true })
			end, path)

			ok(n.exec_lua("return _G.killed") == true)
			ok(n.exec_lua("return _G.previewer.stop_job == nil") == true)
			eq(2, n.exec_lua("return _G.previewer._preview_request_id"))
		end)

		it("ignores callbacks from an outdated preview request", function()
			local path = write_note("secret.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				rawset(_G, "exit_callbacks", {})
				require("memo.crypto").decrypt_to_buffer = function(_, _, on_exit)
					_G.exit_callbacks[#_G.exit_callbacks + 1] = on_exit
					return { close = function() end }
				end

				_G.previewer:populate_preview_buf(path_arg)
				_G.previewer:populate_preview_buf(path_arg)
				_G.exit_callbacks[1]({ code = 0 }, nil)
			end, path)

			ok(not n.exec_lua("return _G.posted == true"))

			n.exec_lua("_G.exit_callbacks[2]({ code = 0 }, nil)")

			ok(n.exec_lua("return _G.posted == true") == true)
		end)

		it("delegates non-encrypted files to the builtin previewer", function()
			local path = NOTES_DIR .. "/plain.txt"
			helpers.write_file(path, "plain body\n")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				local super = _G.Previewer.super
				local original = super.populate_preview_buf

				super.populate_preview_buf = function(_, entry_str)
					rawset(_G, "super_entry", entry_str)
					return true
				end

				local ok_arg, err = pcall(function()
					_G.previewer:populate_preview_buf(path_arg)
				end)

				super.populate_preview_buf = original
				rawset(_G, "fallback", { ok = ok_arg, err = err })
			end, path)

			eq(path, n.exec_lua("return _G.super_entry"))
			ok(n.exec_lua("return _G.fallback.ok") == true)
		end)

		it("reuses the cached preview for an unchanged note", function()
			local path = write_note("cached.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				_G.previewer.bcache:set({
					path = path_arg,
					tick = require("memo.utils").file_signature(path_arg),
				}, vim.api.nvim_create_buf(false, true))

				_G.previewer._apply_cached_preview = function(_, entry, cached)
					rawset(_G, "applied_cache", { entry = entry, cached = cached })
				end

				require("memo.crypto").decrypt_to_buffer = function()
					rawset(_G, "decrypted", true)
					return nil
				end

				_G.previewer:populate_preview_buf(path_arg)
			end, path)

			eq("table", n.exec_lua("return type(_G.applied_cache)"))
			eq(path, n.exec_lua("return _G.applied_cache.entry.path"))
			ok(n.exec_lua("return _G.decrypted == nil") == true)
		end)

		it("decrypts again when the cached note changed", function()
			local path = write_note("cached.md.gpg")

			new_previewer({ cwd = NOTES_DIR })
			n.exec_lua(function(...)
				local path_arg = ...
				_G.previewer.bcache:set({
					path = path_arg,
					tick = "an outdated signature",
				}, vim.api.nvim_create_buf(false, true))

				_G.previewer._apply_cached_preview = function()
					rawset(_G, "applied_cache", true)
				end

				require("memo.crypto").decrypt_to_buffer = function(_, bufnr, on_exit)
					vim.bo[bufnr].modifiable = true
					vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { "fresh body" })
					vim.schedule(function()
						on_exit({ code = 0, signal = 0 }, nil)
					end)

					return { close = function() end }
				end

				_G.previewer:populate_preview_buf(path_arg)
			end, path)

			t.retry(nil, 5000, function()
				ok(n.exec_lua("return _G.posted == true") == true)
			end)

			eq({ "fresh body" }, n.exec_lua("return vim.api.nvim_buf_get_lines(_G.tmpbuf, 0, -1, false)"))
			ok(n.exec_lua("return _G.applied_cache == nil") == true)
		end)
	end)
end)
