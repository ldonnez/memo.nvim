local helpers = require("tests.helpers")
local child = helpers.new_child_neovim()

describe("gpg", function()
	before_each(function()
		helpers.setup_test_env()

		child.restart({
			"-u",
			"scripts/minimal_init.lua",
		})

		-- Load tested plugin
		child.lua([[ M = require('memo.gpg') ]])
	end)

	after_each(function()
		helpers.cleanup_test_env()
		child.stop()
		helpers.kill_gpg_agent()
	end)

	it("correctly prompts for the password of the default key without target_path", function()
		local password = "testpassword"
		helpers.create_gpg_key("mock-password@example.com", password)

		local result = child.lua(
			[[
        local password = ...
        local gpg = require("memo.gpg")

        gpg.prompt_passphrase = function(label)
          captured_prompt = label
          return password
        end

        return M.unlock_key()
    ]],
			{ password }
		)

		MiniTest.expect.equality(result, true)
	end)

	it("does not cache password when its wrong", function()
		local password = "testpassword"
		local keyid = "mock-wrong-password@example.com"
		helpers.create_gpg_key(keyid, password)

		local result = child.lua(
			[[
        local password = ...
        local gpg = require("memo.gpg")

        gpg.prompt_passphrase = function()
          return password
        end

        local ok, fail = M.unlock_key()

        return { ok = ok, fail = fail }
    ]],
			{ "wrong-password" }
		)

		MiniTest.expect.equality(result.ok, nil)
		MiniTest.expect.equality(result.fail, "GPG: incorrect passphrase")
		MiniTest.expect.equality(child.cmd_capture("messages"), "")
	end)

	it("gets correct gpg key from encrypted file", function()
		local encrypted = "/tmp/plain.txt.gpg"
		local key_id = helpers.create_gpg_key("mock@example.com")

		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua_get("M.get_file_key_ids(...)", { encrypted })

		MiniTest.expect.equality(result, { key_id })
	end)

	it("gets the key encryption mode from an encrypted file", function()
		local encrypted = "/tmp/gpg_encryption_mode_key.txt.gpg"
		helpers.create_gpg_key("mode-key@example.com")
		helpers.encrypt_file(encrypted, "key encrypted")

		MiniTest.expect.equality(child.lua_get("M.get_encryption_mode(...)", { encrypted }), "key")
	end)

	it("gets the passphrase encryption mode from a symmetric file", function()
		local encrypted = "/tmp/gpg_encryption_mode_passphrase.txt.gpg"
		helpers.encrypt_symmetric_file(encrypted, "passphrase encrypted", "mode-pass")

		MiniTest.expect.equality(child.lua_get("M.get_encryption_mode(...)", { encrypted }), "passphrase")
	end)

	it("does not get key from file when its not encrypted", function()
		local encrypted = "/tmp/plain.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.write_file(encrypted, "Hello World")
		local result = child.lua_get("M.get_file_key_ids(...)", { encrypted })

		MiniTest.expect.equality(result, {})
	end)

	it("detects multiple key IDs in a single encrypted file", function()
		local encrypted = "/tmp/multi.txt.gpg"

		local key1 = "user1@example.com"
		local key2 = "user2@example.com"

		local id1 = helpers.create_gpg_key(key1, "pass1")
		local id2 = helpers.create_gpg_key(key2, "pass2")

		helpers.encrypt_file(encrypted, "Hello world!", { env = { GPG_RECIPIENTS = key1 .. "," .. key2 } })

		local result = child.lua_get("M.get_file_key_ids(...)", { encrypted })

		-- Sort to ensure order
		table.sort(result)
		local expected = { id1, id2 }
		table.sort(expected)

		MiniTest.expect.equality(result, expected)
	end)

	it("selects the correct secret key from a list of recipients", function()
		local encrypted = "/tmp/mixed.txt.gpg"
		local password = "mypass"
		local my_id = helpers.create_gpg_key("me@example.com", password)
		local foreign_id = helpers.create_gpg_key("foreign@example.com", "foreign-pass")

		-- Both are recipients, but only mine has a secret key to read it with,
		-- so the foreign one has to be skipped.
		--- @diagnostic disable-next-line: param-type-mismatch
		helpers.delete_gpg_secret_key(foreign_id)

		helpers.encrypt_file(encrypted, "Hello world!", {
			env = { GPG_RECIPIENTS = "me@example.com,foreign@example.com" },
		})

		-- It should prompt for my_id, NOT foreign_id
		local result_id = child.lua(
			[[
        local password, encrypted = ...
        local captured_prompt = ""

        require("memo.gpg").prompt_passphrase = function(label)
            captured_prompt = label
            return password
        end

        M.unlock_key(encrypted)
        return captured_prompt
       ]],
			{ password, encrypted }
		)

		MiniTest.expect.equality(result_id, "Mock Test Key <me@example.com> (" .. my_id .. ")")
		-- Picking the wrong key would have failed to cache its passphrase.
		MiniTest.expect.equality(child.cmd_capture("messages"), "")
	end)

	it("aborts execution when the key cannot be unlocked", function()
		local encrypted = "/tmp/gpg_abort.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua(
			[[
       local encrypted = ...
       M.unlock_key = function() return false end

       return M.decrypt(encrypted)
        ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result, vim.NIL)
	end)

	it("decrypts a key note once the key is unlocked", function()
		local encrypted = "/tmp/gpg_key_note.txt.gpg"
		local password = "key-pass"
		helpers.create_gpg_key("mock@example.com", password)
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua(
			[[
        local password, encrypted = ...
        M.prompt_passphrase = function() return password end

        return M.decrypt(encrypted):wait()
    ]],
			{ password, encrypted }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(vim.trim(result.stdout or ""), "Hello world!")
		MiniTest.expect.equality(child.cmd_capture("messages"), "")
	end)

	it("does not decrypt a note encrypted to another key", function()
		local encrypted = "/tmp/gpg_other_key.txt.gpg"
		local other_password = "other-key-pass"

		local note_key = helpers.create_gpg_key("note-key@example.com", "note-key-pass")
		helpers.create_gpg_key("other-key@example.com", other_password)

		helpers.encrypt_file(encrypted, "Hello world!", { env = { GPG_RECIPIENTS = "note-key@example.com" } })

		-- The note is only readable with its own key, so deleting it leaves the other key in the keyring.
		--- @diagnostic disable-next-line: param-type-mismatch
		helpers.delete_gpg_key(note_key)

		local result = child.lua(
			[[
        local password, encrypted = ...
        M.prompt_passphrase = function() return password end

        return M.decrypt(encrypted):wait()
    ]],
			{ other_password, encrypted }
		)

		MiniTest.expect.equality(result.code ~= 0, true)
		MiniTest.expect.equality((result.stdout or ""):find("Hello world!", 1, true), nil)
		-- The failure arrives on stderr; gpg leaves the reporting to callers.
		MiniTest.expect.equality(result.stderr:find("No secret key", 1, true) ~= nil, true)
		MiniTest.expect.equality(child.cmd_capture("messages"), "")
	end)

	it("returns the failing result without notifying; callers own error reporting", function()
		local encrypted = "/tmp/gpg_corrupt.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.write_file(encrypted, "not a note")

		local result = child.lua(
			[[
        local encrypted = ...
        M.unlock_key = function() return true end

        return M.decrypt(encrypted):wait()
    ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result.code ~= 0, true)

		MiniTest.expect.equality(child.cmd_capture("messages"), "")
	end)

	it("surfaces a missing executable instead of waiting forever", function()
		local result = child.lua(
			[[
        local path = ...
        local memo_dir = vim.fn.fnamemodify(vim.fn.exepath("memo"), ":h")
        local kept = vim.tbl_filter(function(entry)
          return entry ~= memo_dir
        end, vim.split(vim.env.PATH, ":", { trimempty = true }))

        vim.env.PATH = table.concat(kept, ":")

        local ok, err = pcall(function()
          return require("memo.gpg").encrypt(path, { "Hello world!" })
        end)

        return { ok = ok, err = tostring(err) }
      ]],
			{ "/tmp/gpg_missing_memo.md.gpg" }
		)

		MiniTest.expect.equality(result.ok, false)
		MiniTest.expect.equality(result.err:find("memo", 1, true) ~= nil, true)
		MiniTest.expect.equality(vim.fn.filereadable("/tmp/gpg_missing_memo.md.gpg"), 0)
	end)

	it("clears a cached passphrase when asynchronous decryption cannot start", function()
		local encrypted = "/tmp/gpg_missing_memo_decrypt.gpg"
		local passphrase = "sym-pass"
		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = child.lua(
			[[
        local encrypted, passphrase = ...
        local memo_dir = vim.fn.fnamemodify(vim.fn.exepath("memo"), ":h")
        local kept = vim.tbl_filter(function(entry)
          return entry ~= memo_dir
        end, vim.split(vim.env.PATH, ":", { trimempty = true }))

        vim.env.PATH = table.concat(kept, ":")
        local bufnr = vim.api.nvim_create_buf(true, false)
        vim.b[bufnr].memo_symmetric_passphrase = passphrase

        local called, callback_result = false, nil
        local task = M.decrypt(encrypted, bufnr, nil, function(result)
          called = true
          callback_result = result
        end)

        local completed = task and task:wait()
        vim.wait(1000, function()
          return vim.b[bufnr].memo_symmetric_passphrase == nil
        end)

        return {
          task_nil = task == nil,
          completed_code = completed and completed.code,
          called = called,
          callback_code = callback_result and callback_result.code,
          cached_passphrase = vim.b[bufnr].memo_symmetric_passphrase,
        }
      ]],
			{ encrypted, passphrase }
		)

		MiniTest.expect.equality(result.task_nil, false)
		MiniTest.expect.equality(result.completed_code, 127)
		MiniTest.expect.equality(result.called, true)
		MiniTest.expect.equality(result.callback_code, 127)
		MiniTest.expect.equality(result.cached_passphrase, nil)
	end)

	it("returns a GPG startup error when packet inspection cannot start", function()
		local encrypted = "/tmp/gpg_missing_gpg_decrypt.gpg"
		helpers.create_gpg_key("missing-gpg@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua(
			[[
        local encrypted = ...
        -- An empty PATH reliably makes the executable unavailable, including
        -- when /bin and /usr/bin are separate PATH entries.
        vim.env.PATH = ""
        local task, err = M.decrypt(encrypted)
        return { task_nil = task == nil, err = err }
      ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result.task_nil, true)
		MiniTest.expect.equality(result.err:find("gpg", 1, true) ~= nil, true)
	end)

	it("hands the passphrase of a passphrase note to memo on stdin", function()
		local encrypted = "/tmp/gpg_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = child.lua(
			[[
        local passphrase, encrypted = ...
        M.prompt_passphrase = function() return passphrase end

        return M.decrypt(encrypted):wait()
    ]],
			{ passphrase, encrypted }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(vim.trim(result.stdout or ""), "Hello world!")
	end)

	it("prompts for the passphrase of a passphrase note by file name", function()
		local encrypted = "/tmp/gpg_symmetric_label.txt.gpg"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", "sym-pass")

		local label = child.lua(
			[[
        local encrypted = ...
        local prompted = nil

        M.prompt_passphrase = function(l)
          prompted = l
          return l
        end

        M.decrypt(encrypted):wait()

        return prompted
    ]],
			{ encrypted }
		)

		MiniTest.expect.equality(label, "note gpg_symmetric_label.txt.gpg (symmetric)")
	end)

	it("encrypts a key note without prompting for anything", function()
		local note = "/tmp/gpg_encrypt_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")

		local result = child.lua(
			[[
        local note = ...
        local prompts = 0

        M.prompt_passphrase = function()
          prompts = prompts + 1
          return ""
        end

        return { prompts = prompts, code = M.encrypt(note, { "Hello world!" }).code }
    ]],
			{ note }
		)

		MiniTest.expect.equality(result, { prompts = 0, code = 0 })

		local decrypted = helpers.decrypt_file(note)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)

	it("encrypts a passphrase note with a passphrase", function()
		local note = "/tmp/gpg_encrypt_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function() return passphrase end

        return { code = M.encrypt(note, { "Hello world!" }).code }
    ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)

	it("keeps every note line when the passphrase shares stdin", function()
		local note = "/tmp/gpg_encrypt_symmetric_lines.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function() return passphrase end

        return { code = M.encrypt(note, { "Line 1", "Line 2", "Line 3" }).code }
    ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Line 1\nLine 2\nLine 3")
	end)

	it("encrypts to the passphrase of a new note when the passphrase mode is configured", function()
		local note = "/tmp/gpg_encrypt_new_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function() return passphrase end

        return { code = M.encrypt(note, { "Hello world!" }, { mode = "passphrase" }).code }
    ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)

	it("encrypts to the key of a note that does not exist yet by default", function()
		local note = "/tmp/gpg_encrypt_new_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")

		local result = child.lua(
			[[
        local note = ...
        local prompts = 0

        M.prompt_passphrase = function()
          prompts = prompts + 1
          return ""
        end

        return { prompts = prompts, code = M.encrypt(note, { "Hello world!" }).code }
    ]],
			{ note }
		)

		MiniTest.expect.equality(result, { prompts = 0, code = 0 })
		MiniTest.expect.equality(helpers.is_symmetric_file(note), false)

		local decrypted = helpers.decrypt_file(note)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)

	it("keeps an existing key note on the key even when the passphrase mode is configured", function()
		local note = "/tmp/gpg_keep_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(note, "Line 1\n")

		local result = child.lua(
			[[
        local note = ...
        return { code = M.encrypt(note, { "Hello world!" }, { mode = "passphrase" }).code }
      ]],
			{ note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), false)

		local decrypted = helpers.decrypt_file(note)
		MiniTest.expect.equality(decrypted.code, 0)
		--- @diagnostic disable-next-line: param-type-mismatch, need-check-nil
		MiniTest.expect.equality(decrypted.stdout:find("Hello world!") ~= nil, true)
	end)

	it("keeps an existing passphrase note on the passphrase even when the key mode is configured", function()
		local note = "/tmp/gpg_keep_sym.txt.gpg"
		local passphrase = "sym-pass"
		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function() return passphrase end

        return { code = M.encrypt(note, { "Hello world!" }, { mode = "key" }).code }
      ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(decrypted.code, 0)
		--- @diagnostic disable-next-line: param-type-mismatch, need-check-nil
		MiniTest.expect.equality(decrypted.stdout:find("Hello world!") ~= nil, true)
	end)

	it("writes nothing when the passphrase of a new passphrase note is dismissed", function()
		local note = "/tmp/gpg_encrypt_new_dismissed.txt.gpg"

		local result = child.lua(
			[[
        local note = ...
        M.prompt_passphrase = function() return "" end

        local written = M.encrypt(note, { "Hello world!" }, { mode = "passphrase" })

        return { nil_result = written == nil }
    ]],
			{ note }
		)

		-- A dismissed prompt is a cancellation: no result object.
		MiniTest.expect.equality(result, { nil_result = true })
		MiniTest.expect.equality(vim.fn.filereadable(note), 0)
	end)

	it("writes nothing when the passphrase of a passphrase note is dismissed", function()
		local note = "/tmp/gpg_encrypt_dismissed.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = child.lua(
			[[
        local note = ...
        M.prompt_passphrase = function() return "" end

        local written = M.encrypt(note, { "Hello world!" })

        return { nil_result = written == nil }
    ]],
			{ note }
		)

		MiniTest.expect.equality(result, { nil_result = true })

		-- The note keeps what it held instead of becoming an empty or broken one.
		local kept = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(vim.trim(kept.stdout or ""), "Line 1")
	end)

	it("writes nothing when the confirmation of a new passphrase note does not match", function()
		local note = "/tmp/gpg_encrypt_new_mismatch.txt.gpg"

		local result = child.lua(
			[[
        local note = ...
        local answers = { "first answer", "second answer" }
        local prompts = 0

        M.prompt_passphrase = function()
          prompts = prompts + 1
          return answers[prompts]
        end

        local written, fail = M.encrypt(note, { "Hello world!" }, { mode = "passphrase" })

        return { prompts = prompts, nil_result = written == nil, reason = fail or false }
    ]],
			{ note }
		)

		-- A mismatch runs no command, yet is a failure the caller reports.
		MiniTest.expect.equality(result.prompts, 2)
		MiniTest.expect.equality(result.nil_result, true)
		MiniTest.expect.equality(result.reason:find("passphrases do not match", 1, true) ~= nil, true)
		MiniTest.expect.equality(vim.fn.filereadable(note), 0)
	end)

	it("keeps the passphrase out of the command it hands it over in", function()
		local encrypted = "/tmp/gpg_symmetric_argv.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = child.lua(
			[[
        local passphrase, encrypted = ...
        M.prompt_passphrase = function() return passphrase end

        local seen
        local written = ""
        local system = vim.system
        vim.system = function(cmd, opts, on_exit)
          local obj = system(cmd, opts, on_exit)

          -- Pick the call that hands the passphrase to memo, not the gpg calls
          -- detecting the passphrase note, and record what reaches its stdin.
          if vim.tbl_contains(cmd, "memo") then
            local write = obj.write
            obj.write = function(self, data)
              if data then written = written .. data end
              return write(self, data)
            end
            seen = { cmd = cmd, env = opts and opts.env, stdin = opts and opts.stdin }
          end

          return obj
        end

        M.decrypt(encrypted):wait()

        return {
          cmd = seen and seen.cmd or {},
          env = seen and seen.env or nil,
          stdin = seen and seen.stdin or nil,
          written = written,
        }
    ]],
			{ passphrase, encrypted }
		)

		MiniTest.expect.equality(result.cmd, { "memo", "decrypt", encrypted, "--passphrase-fd", "0" })
		-- The passphrase has to travel on stdin, not in the arguments or the
		-- environment.
		MiniTest.expect.equality(vim.tbl_contains(result.cmd, passphrase), false)
		MiniTest.expect.equality(result.env, nil)
		MiniTest.expect.equality(result.stdin, true)
		MiniTest.expect.equality(result.written, passphrase .. "\n")
	end)

	it("keeps the passphrase of an encrypted note out of the command", function()
		local note = "/tmp/gpg_symmetric_encrypt_argv.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Line 1\n", passphrase)

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function() return passphrase end

        local seen
        local written = ""
        local system = vim.system
        vim.system = function(cmd, opts, on_exit)
          local obj = system(cmd, opts, on_exit)

          if vim.tbl_contains(cmd, "memo") then
            local write = obj.write
            obj.write = function(self, data)
              if data then written = written .. data end
              return write(self, data)
            end
            seen = { cmd = cmd, env = opts and opts.env, stdin = opts and opts.stdin }
          end

          return obj
        end

        M.encrypt(note, { "Hello world!" })

        return { seen = seen, written = written }
    ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.seen.cmd, { "memo", "encrypt", "--symmetric", note, "--passphrase-fd", "0" })
		MiniTest.expect.equality(vim.tbl_contains(result.seen.cmd, passphrase), false)
		MiniTest.expect.equality(result.seen.env, nil)
		MiniTest.expect.equality(result.seen.stdin, true)
		MiniTest.expect.equality(result.written, passphrase .. "\nHello world!\n")
	end)

	it("keeps the caller's options when it hands the passphrase over", function()
		local encrypted = "/tmp/gpg_symmetric_opts.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = child.lua(
			[[
        local passphrase, encrypted = ...
        M.prompt_passphrase = function() return passphrase end

        -- A stdout handler the caller owns only runs if its options reach memo.
        local seen = ""
        local opts = {
          stdout = function(_, data)
            seen = seen .. (data or "")
            return true
          end,
        }

        local obj = M.decrypt(encrypted, nil, opts):wait()

        return { code = obj.code, seen = seen }
    ]],
			{ passphrase, encrypted }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(vim.trim(result.seen), "Hello world!")
		MiniTest.expect.equality(child.cmd_capture("messages"), "")
	end)

	it("reports the result through the callback when given one", function()
		local encrypted = "/tmp/gpg_callback.txt.gpg"
		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		child.lua(
			[[
        local encrypted = ...
        _G.called_with = nil

        M.decrypt(encrypted, nil, {}, function(obj)
          _G.called_with = obj.code
        end)
    ]],
			{ encrypted }
		)

		child.wait_until(function()
			return child.lua_get("_G.called_with ~= nil") == true
		end)

		MiniTest.expect.equality(child.lua_get("_G.called_with"), 0)
	end)

	it("runs decrypts with a default timeout that a caller can override", function()
		local result = child.lua([[
      local gpg = require("memo.gpg")
      local seen
      local original = vim.system
      vim.system = function(_, opts, on_exit)
        seen = opts
        local result = { code = 0, stdout = "", stderr = "" }

        if on_exit then
          on_exit(result)
        end

        return {
          wait = function()
            return result
          end,
          close = function() end,
        }
      end

      gpg.decrypt("whatever.gpg")
      local default = seen and seen.timeout

      gpg.decrypt("whatever.gpg", nil, { timeout = 1234 })
      local explicit = seen and seen.timeout

      vim.system = original
      return { default = default, explicit = explicit }
    ]])

		MiniTest.expect.equality(result.default, 30000)
		MiniTest.expect.equality(result.explicit, 1234)
	end)

	it("kills a decrypt that outlives the timeout", function()
		local encrypted = "/tmp/gpg_timeout.txt.gpg"
		helpers.create_gpg_key("timeout@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		-- A `memo` that hangs, so the decrypt outlives the timeout. `exec` keeps
		-- the sleeping process the one vim.system kills.
		local fake_dir = vim.fn.tempname()
		vim.fn.mkdir(fake_dir, "p")
		helpers.write_file(fake_dir .. "/memo", "#!/bin/sh\nexec sleep 10\n")
		vim.fn.system({ "chmod", "+x", fake_dir .. "/memo" })

		child.lua(
			[[
        local encrypted, fake_dir = ...
        _G.result = nil
        -- The timeout is under test, so skip the key unlock path.
        require("memo.gpg").unlock_key = function() return true end
        vim.env.PATH = fake_dir .. ":" .. vim.env.PATH
        require("memo.gpg").decrypt(encrypted, nil, { timeout = 300 }, function(obj)
          _G.result = obj
        end)
    ]],
			{ encrypted, fake_dir }
		)

		child.wait_until(function()
			return child.lua_get("_G.result ~= nil") == true
		end, 6000)

		MiniTest.expect.equality(child.lua_get("_G.result.code"), 124)
	end)

	it("cancels a decrypt when its task is closed", function()
		local encrypted = "/tmp/gpg_cancel.txt.gpg"
		helpers.create_gpg_key("cancel@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local fake_dir = vim.fn.tempname()
		vim.fn.mkdir(fake_dir, "p")
		helpers.write_file(fake_dir .. "/memo", "#!/bin/sh\nexec sleep 10\n")
		vim.fn.system({ "chmod", "+x", fake_dir .. "/memo" })

		child.lua(
			[[
        local encrypted, fake_dir = ...
        _G.cancelled = false
        require("memo.gpg").unlock_key = function() return true end
        vim.env.PATH = fake_dir .. ":" .. vim.env.PATH

        local task = require("memo.gpg").decrypt(encrypted)
        task:close(function()
          _G.cancelled = true
        end)
    ]],
			{ encrypted, fake_dir }
		)

		child.wait_until(function()
			return child.lua_get("_G.cancelled") == true
		end, 6000)
	end)

	it("prompts once for a passphrase and keeps it in the buffer", function()
		local encrypted = "/tmp/gpg_symmetric_cache.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		local result = child.lua(
			[[
        local passphrase, encrypted = ...
        local prompts = 0

        M.prompt_passphrase = function()
          prompts = prompts + 1
          return passphrase
        end

        local bufnr = vim.api.nvim_create_buf(true, false)

        -- The second read takes the passphrase the first one left in the buffer.
        local first = M.decrypt(encrypted, bufnr):wait()
        local second = M.decrypt(encrypted, bufnr):wait()

        return {
          prompts = prompts,
          cached = vim.b[bufnr].memo_symmetric_passphrase,
          codes = { first.code, second.code },
        }
    ]],
			{ passphrase, encrypted }
		)

		MiniTest.expect.equality(result, { prompts = 1, cached = passphrase, codes = { 0, 0 } })
	end)

	it("prompts again after a failed decrypt instead of reusing the wrong passphrase", function()
		local encrypted = "/tmp/gpg_symmetric_retry.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", passphrase)

		child.lua(
			[[
        local passphrase, encrypted = ...
        _G.encrypted = encrypted
        _G.prompts = 0
        _G.bufnr = vim.api.nvim_create_buf(true, false)

        M.prompt_passphrase = function()
          _G.prompts = _G.prompts + 1
          -- Wrong on the first attempt, correct on the retry.
          return _G.prompts == 1 and "wrong-pass" or passphrase
        end

        _G.first = M.decrypt(encrypted, _G.bufnr):wait()
    ]],
			{ passphrase, encrypted }
		)

		MiniTest.expect.equality(child.lua_get("_G.first.code"), 1)

		-- Process the child Neovim's scheduled cleanup before retrying.
		child.lua([[
        assert(vim.wait(1000, function()
          return vim.b[_G.bufnr].memo_symmetric_passphrase == nil
        end), "passphrase was not cleared after failed decrypt")
    ]])

		child.lua("_G.second = M.decrypt(_G.encrypted, _G.bufnr):wait()")

		MiniTest.expect.equality({
			prompts = child.lua_get("_G.prompts"),
			codes = { child.lua_get("_G.first.code"), child.lua_get("_G.second.code") },
		}, {
			prompts = 2,
			codes = { 1, 0 },
		})
	end)

	it("keeps nothing in the buffer when the passphrase prompt is dismissed", function()
		local encrypted = "/tmp/gpg_symmetric_dismissed.txt.gpg"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", "sym-pass")

		local result = child.lua(
			[[
        local encrypted = ...
        M.prompt_passphrase = function() return "" end

        local bufnr = vim.api.nvim_create_buf(true, false)

        return {
          is_nil = M.decrypt(encrypted, bufnr) == nil,
          cached = vim.b[bufnr].memo_symmetric_passphrase ~= nil,
        }
    ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result, { is_nil = true, cached = false })
	end)

	it("forgets the passphrase when the buffer holding it is wiped", function()
		local encrypted = "/tmp/gpg_symmetric_wiped.txt.gpg"

		helpers.encrypt_symmetric_file(encrypted, "Hello world!", "sym-pass")

		local result = child.lua(
			[[
        local encrypted = ...
        M.prompt_passphrase = function() return "sym-pass" end

        local bufnr = vim.api.nvim_create_buf(true, false)
        M.decrypt(encrypted, bufnr):wait()
        local wipes = vim.api.nvim_get_autocmds({ event = "BufWipeout", buffer = bufnr })

        -- Wiping frees the buffer variables anyway, so what clears a passphrase
        -- early is the callback: running it shows what it clears.
        vim.api.nvim_exec_autocmds("BufWipeout", { buffer = bufnr })

        return {
          is_nil = vim.b[bufnr].memo_symmetric_passphrase == nil,
          wipes = #wipes,
        }
    ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result, { is_nil = true, wipes = 1 })
	end)

	it("encrypts a new note with the passphrase mode", function()
		local note = "/tmp/gpg_encrypt_mode_passphrase.txt.gpg"
		local passphrase = "sym-pass"

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function()
          return passphrase
        end

        return M.encrypt(note, { "Hello world!" }, { mode = "passphrase" })
    ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)

	it("encrypts a new note with the key mode", function()
		local note = "/tmp/gpg_encrypt_mode_key.txt.gpg"
		helpers.create_gpg_key("mock@example.com")

		local result = child.lua(
			[[
        local note = ...
        local prompts = 0

        M.prompt_passphrase = function()
          prompts = prompts + 1
          return ""
        end

        local encrypted = M.encrypt(note, { "Hello world!" }, { mode = "key" })

        return { code = encrypted.code, prompts = prompts }
    ]],
			{ note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(result.prompts, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), false)

		local decrypted = helpers.decrypt_file(note)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)

	it("uses the requested key mode when replacing a passphrase note", function()
		local note = "/tmp/gpg_force_key_mode.txt.gpg"
		local passphrase = "sym-pass"
		helpers.create_gpg_key("mock@example.com")

		helpers.encrypt_symmetric_file(note, "Hello world!", passphrase)
		local result = child.lua(
			[[
        local note = ...
        return M.encrypt(note, { "Rewritten" }, { mode = "key", force_mode = true })
    ]],
			{ note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), false)
		MiniTest.expect.equality(vim.trim(helpers.decrypt_file(note).stdout or ""), "Rewritten")
	end)

	it("keeps an existing passphrase note symmetric when a key mode", function()
		local note = "/tmp/gpg_encrypt_existing_symmetric.txt.gpg"
		local passphrase = "sym-pass"

		helpers.encrypt_symmetric_file(note, "Hello world!", passphrase)

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function() return passphrase end

        return M.encrypt(note, { "Rewritten" }, { mode = "key" })
    ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Rewritten")
	end)

	it("keeps an existing key note key-encrypted when a passphrase mode", function()
		local note = "/tmp/gpg_encrypt_existing_key.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(note, "Hello world!")

		local result = child.lua(
			[[
        local note = ...
        local prompts = 0

        M.prompt_passphrase = function()
          prompts = prompts + 1
          return "irrelevant"
        end

        local encrypted = M.encrypt(note, { "Rewritten" }, { mode = "passphrase" })

        return { code = encrypted.code, prompts = prompts }
    ]],
			{ note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(result.prompts, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), false)

		local decrypted = helpers.decrypt_file(note)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Rewritten")
	end)

	it("keeps the key passphrase out of the command that caches it", function()
		local password = "key-argv-pass"
		helpers.create_gpg_key("mock-argv@example.com", password)

		local result = child.lua(
			[[
        local password = ...
        local seen = {}
        local system = vim.system
        vim.system = function(cmd, opts, on_exit)
          table.insert(seen, { cmd = cmd })
          return system(cmd, opts, on_exit)
        end

        M.prompt_passphrase = function() return password end
        local ok = M.unlock_key()

        return { ok = ok, seen = seen }
      ]],
			{ password }
		)

		MiniTest.expect.equality(result.ok, true)

		-- The caching call hands the passphrase over stdin (--passphrase-fd 0),
		-- so it must not appear among the arguments of any gpg invocation.
		local caching = {}
		for _, call in ipairs(result.seen) do
			if vim.tbl_contains(call.cmd, "--passphrase-fd") then
				caching[#caching + 1] = call.cmd
			end
		end

		MiniTest.expect.equality(#caching >= 1, true)
		for _, cmd in ipairs(caching) do
			MiniTest.expect.equality(vim.tbl_contains(cmd, password), false)
			MiniTest.expect.equality(vim.tbl_contains(cmd, "--passphrase"), false)
		end
	end)

	it("encrypts a zero-byte existing file with the passphrase mode", function()
		local note = "/tmp/gpg_encrypt_zero_symmetric.txt.gpg"
		local passphrase = "zero-pass"

		helpers.write_file(note, "")

		local result = child.lua(
			[[
        local passphrase, note = ...
        M.prompt_passphrase = function() return passphrase end

        local written = M.encrypt(note, { "Hello world!" }, { mode = "passphrase" })

        return { code = written.code, stderr = written.stderr }
      ]],
			{ passphrase, note }
		)

		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, passphrase)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)

	it("does not get key IDs from an empty file", function()
		local path = "/tmp/gpg_empty_packets.txt.gpg"
		helpers.write_file(path, "")

		local result = child.lua_get("M.get_file_key_ids(...)", { path })

		MiniTest.expect.equality(result, {})
	end)

	it("does not get key IDs from garbage gpg output", function()
		local path = "/tmp/gpg_garbage_packets.txt.gpg"
		helpers.write_file(path, "\0\1 not gpg packets at all")

		local result = child.lua_get("M.get_file_key_ids(...)", { path })

		MiniTest.expect.equality(result, {})
	end)

	it("caches the default key unlock and does not probe it again", function()
		helpers.create_gpg_key("mock@example.com")

		local result = child.lua([[
      local gpg = require("memo.gpg")

      local original = vim.system
      local probes = 0
      vim.system = function(cmd, opts, on_exit)
        if type(cmd) == "table" and cmd[1] == "gpg" and vim.tbl_contains(cmd, "--sign") then
          probes = probes + 1
        end
        return original(cmd, opts, on_exit)
      end

      gpg.unlock_key()
      local first = probes
      gpg.unlock_key()
      local second = probes

      vim.system = original
      return { first = first, second = second }
    ]])

		-- The first check probes gpg-agent; the second is served from the cache.
		MiniTest.expect.equality(result.first, 1)
		MiniTest.expect.equality(result.second, 1)
	end)

	it("does not cache a key that stays locked", function()
		local encrypted = "/tmp/gpg_locked.txt.gpg"
		local password = "locked-pass"

		helpers.create_gpg_key("mock@example.com", password)
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua(
			[[
      local encrypted = ...
      local gpg = require("memo.gpg")

      gpg.prompt_passphrase = function() return "" end
      local declined = gpg.unlock_key(encrypted)

      local original = vim.system
      local probes = 0
      vim.system = function(cmd, opts, on_exit)
        if type(cmd) == "table" and cmd[1] == "gpg"
            and vim.tbl_contains(cmd, "--sign")
            and not vim.tbl_contains(cmd, "--passphrase-fd") then
          probes = probes + 1
        end
        return original(cmd, opts, on_exit)
      end

      local again = gpg.unlock_key(encrypted)

      vim.system = original
      return { declined = declined, again = again, probes = probes }
    ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result.declined, nil)
		MiniTest.expect.equality(result.again, nil)
		-- A "no" is never cached, so the second attempt probes the agent again.
		MiniTest.expect.equality(result.probes >= 1, true)
	end)

	it("marks the key unlocked after its passphrase is accepted", function()
		local encrypted = "/tmp/gpg_mark_unlocked.txt.gpg"
		local password = "mark-pass"

		helpers.create_gpg_key("mock@example.com", password)
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua(
			[[
      local password, encrypted = ...
      local gpg = require("memo.gpg")

      local prompts = 0
      gpg.prompt_passphrase = function()
        prompts = prompts + 1
        return password
      end

      local original = vim.system
      local probes = 0
      vim.system = function(cmd, opts, on_exit)
        if type(cmd) == "table" and cmd[1] == "gpg"
            and vim.tbl_contains(cmd, "--sign")
            and not vim.tbl_contains(cmd, "--passphrase-fd") then
          probes = probes + 1
        end
        return original(cmd, opts, on_exit)
      end

      local first = gpg.unlock_key(encrypted)
      local probes_after_first = probes
      local second = gpg.unlock_key(encrypted)
      local probes_after_second = probes

      vim.system = original
      return {
        first = first,
        second = second,
        prompts = prompts,
        probes_after_first = probes_after_first,
        probes_after_second = probes_after_second,
      }
    ]],
			{ password, encrypted }
		)

		MiniTest.expect.equality(result.first, true)
		MiniTest.expect.equality(result.second, true)
		-- Caching the passphrase unlocks the key, so the second call neither
		-- prompts nor probes the agent.
		MiniTest.expect.equality(result.prompts, 1)
		MiniTest.expect.equality(result.probes_after_first, 1)
		MiniTest.expect.equality(result.probes_after_second, 1)
	end)

	it("forgets the cached unlock when a decrypt still fails", function()
		local encrypted = "/tmp/gpg_forget_on_fail.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		-- A `memo` that fails, so the key is (cached as) unlocked yet the
		-- decrypt reaches its failure path.
		local fake_dir = vim.fn.tempname()
		vim.fn.mkdir(fake_dir, "p")
		helpers.write_file(fake_dir .. "/memo", "#!/bin/sh\nexit 1\n")
		vim.fn.system({ "chmod", "+x", fake_dir .. "/memo" })

		local result = child.lua(
			[[
      local encrypted, fake_dir = ...
      local gpg = require("memo.gpg")

      local original = vim.system
      local probes = 0
      vim.system = function(cmd, opts, on_exit)
        if type(cmd) == "table" and cmd[1] == "gpg"
            and vim.tbl_contains(cmd, "--sign")
            and not vim.tbl_contains(cmd, "--passphrase-fd") then
          probes = probes + 1
        end
        return original(cmd, opts, on_exit)
      end

      -- Warm the cache: one probe, then a cache hit.
      gpg.unlock_key(encrypted)
      gpg.unlock_key(encrypted)
      local warmed = probes

      vim.env.PATH = fake_dir .. ":" .. vim.env.PATH
      local done = false
      gpg.decrypt(encrypted, nil, {}, function() done = true end)
      vim.wait(5000, function() return done end)

      -- The cached unlock was dropped, so this has to probe again.
      gpg.unlock_key(encrypted)
      local after_fail = probes

      vim.system = original
      return { warmed = warmed, after_fail = after_fail }
    ]],
			{ encrypted, fake_dir }
		)

		MiniTest.expect.equality(result.warmed, 1)
		MiniTest.expect.equality(result.after_fail, 2)
	end)

	it("hands every caller its own copy of the key IDs", function()
		local encrypted = "/tmp/gpg_packets_copy.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua(
			[[
      local encrypted = ...
      local gpg = require("memo.gpg")

      local first = gpg.get_file_key_ids(encrypted)
      -- Callers may sort or empty what they get; the cache must not follow.
      table.remove(first, 1)

      local second = gpg.get_file_key_ids(encrypted)
      return { first = first, second = second }
    ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result.first, {})
		MiniTest.expect.equality(#result.second, 1)
	end)

	it("reads the packets again when gpg cannot parse the file", function()
		local plain = "/tmp/gpg_packets_unreadable.txt"
		helpers.write_file(plain, "not an encrypted note")

		local gpg = require("memo.gpg")
		local original = vim.system
		local reads = 0
		vim.system = function()
			reads = reads + 1
			return {
				wait = function()
					return { code = 2, signal = 0, stdout = "", stderr = "no valid OpenPGP data found" }
				end,
			} --[[@as vim.SystemObj]]
		end

		-- The file exists, so it could be cached: only the failed read keeps it
		-- out, and the second call has to shell out again.
		local first = gpg.get_file_key_ids(plain)
		local second = gpg.get_file_key_ids(plain)

		vim.system = original

		MiniTest.expect.equality(reads, 2)
		MiniTest.expect.equality(first, {})
		MiniTest.expect.equality(second, {})
	end)

	it("keeps the packets and unlock cached across decrypts", function()
		local encrypted = "/tmp/gpg_decrypt_cache.txt.gpg"

		helpers.create_gpg_key("mock@example.com")
		helpers.encrypt_file(encrypted, "Hello world!")

		local result = child.lua(
			[[
      local encrypted = ...
      local gpg = require("memo.gpg")

      local original = vim.system
      local reads, probes = 0, 0
      vim.system = function(cmd, opts, on_exit)
        if type(cmd) == "table" and cmd[1] == "gpg" then
          if vim.tbl_contains(cmd, "--list-packets") then
            reads = reads + 1
          end
          if vim.tbl_contains(cmd, "--sign") and not vim.tbl_contains(cmd, "--passphrase-fd") then
            probes = probes + 1
          end
        end
        return original(cmd, opts, on_exit)
      end

      local first = gpg.decrypt(encrypted):wait()
      local after_first = { reads = reads, probes = probes }
      local second = gpg.decrypt(encrypted):wait()
      local after_second = { reads = reads, probes = probes }

      vim.system = original
      return {
        first = first.code,
        second = second.code,
        after_first = after_first,
        after_second = after_second,
      }
    ]],
			{ encrypted }
		)

		MiniTest.expect.equality(result.first, 0)
		MiniTest.expect.equality(result.second, 0)
		MiniTest.expect.equality(result.after_first.reads, 1)
		MiniTest.expect.equality(result.after_first.probes, 1)
		-- The second decrypt reads and probes nothing at all.
		MiniTest.expect.equality(result.after_second.reads, 1)
		MiniTest.expect.equality(result.after_second.probes, 1)
	end)
end)

describe("with no gpg keys", function()
	setup(function()
		helpers.setup_test_env()

		-- A keyring of its own, deliberately empty: key encryption has
		-- nothing to encrypt to, and no fallback is attempted.
		vim.env.GNUPGHOME = helpers.test_home() .. "/.gnupg-empty"
		vim.fn.mkdir(vim.env.GNUPGHOME, "p")
		vim.fn.system({ "chmod", "700", vim.env.GNUPGHOME })
	end)

	teardown(function()
		helpers.cleanup_test_env()
	end)

	it("fails to encrypt to a key, writing nothing, when the keyring has no keys", function()
		local note = "/tmp/memo_no_key.txt.gpg"

		local result = require("memo.gpg").encrypt(note, { "Hello world!" })

		-- No fallback to a passphrase: the write fails and no file appears.
		--- @diagnostic disable-next-line: need-check-nil
		MiniTest.expect.equality(result.code ~= 0, true)
		MiniTest.expect.equality(vim.fn.filereadable(note), 0)
	end)

	it("encrypts with a passphrase when no key is available", function()
		local note = "/tmp/memo_no_key_sym.txt.gpg"
		local gpg = require("memo.gpg")
		local original = gpg.prompt_passphrase
		gpg.prompt_passphrase = function()
			return "no-key-pass"
		end

		local result = gpg.encrypt(note, { "Hello world!" }, { mode = "passphrase" })
		gpg.prompt_passphrase = original

		--- @diagnostic disable-next-line: need-check-nil
		MiniTest.expect.equality(result.code, 0)
		MiniTest.expect.equality(vim.fn.filereadable(note), 1)
		MiniTest.expect.equality(helpers.is_symmetric_file(note), true)

		local decrypted = helpers.decrypt_symmetric_file(note, "no-key-pass")
		MiniTest.expect.equality(decrypted.code, 0)
		MiniTest.expect.equality(vim.trim(decrypted.stdout or ""), "Hello world!")
	end)
end)
