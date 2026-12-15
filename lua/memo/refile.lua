local message = require("memo.message")
local note_io = require("memo.note_io")
local selection = require("memo.selection")
local utils = require("memo.utils")
local window = require("memo.window")
local Template = require("memo.note_template")

local M = {}

---@class RefileConfig: MemoRefileOpts
---@field window MemoWindowConfig
---@field padding MemoRefilePadding
---@field prepend boolean
---@field remove_from_source boolean
---@type table
local DEFAULTS = {
	window = {},
	padding = { top = 0, bottom = 0 },
	prepend = false,
	remove_from_source = false,
}

---@class MemoRefileOpts
---@field range? integer Command range indicator
---@field line1? integer First line of the command range
---@field line2? integer Last line of the command range
---@field path? string destination path; overrides the default target and skips prompting
---@field prompt_path? boolean prompt for a destination instead of using the default target
---@field prepend? boolean insert content before existing destination content
---@field target_header? string insert content below this exact header, creating it when missing
---@field remove_from_source? boolean remove the selection after writing; defaults to false
---@field template? string template with ${cursor} and date/time placeholders; selected text is inserted at the cursor marker
---@field padding? MemoRefilePadding blank lines above and below the refiled content
---@field encryption? GpgEncryptOpts how to encrypt a new destination, "key" when omitted; existing destinations keep their mode
---@field window? MemoWindowConfig Window configuration

---@param target_path string
---@param prompt_path boolean?
---@return string? target
local function resolve_target(target_path, prompt_path)
	if not prompt_path then
		return target_path
	end

	local notes_dir = require("memo.config").notes_dir
	local path = target_path == "" and notes_dir
		or (target_path:sub(1, 1) == "/" and target_path or vim.fs.joinpath(notes_dir, target_path))

	return utils.prompt_note_path(path, "MemoRefile")
end

---@param config RefileConfig
---@param target_path string?
---@param source_buf integer
---@param name string
---@return integer buf
---@return integer win
local function create_refile_window(config, target_path, source_buf, name)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_exec_autocmds("BufReadPre", { buffer = buf, modeline = false })

	local win = window.open(config.window)
	vim.api.nvim_win_set_buf(win, buf)

	vim.bo[buf].buftype = "acwrite"
	vim.bo[buf].bufhidden = "wipe"
	vim.bo[buf].swapfile = false
	vim.bo[buf].undofile = false
	vim.bo[buf].fileencoding = "utf-8"
	vim.api.nvim_buf_set_name(buf, name)
	vim.api.nvim_exec_autocmds("BufReadPost", { buffer = buf, modeline = false })
	vim.bo[buf].filetype = (target_path and utils.get_filetype(target_path)) or vim.bo[source_buf].filetype

	return buf, win
end

---Restores focus to the source window and drops the refile buffer.
---@param source_win integer
---@param refile_win integer
---@param buf integer
local function close_refile(source_win, refile_win, buf)
	if vim.api.nvim_win_is_valid(source_win) then
		if vim.api.nvim_win_is_valid(refile_win) then
			vim.api.nvim_win_close(refile_win, true)
		end

		vim.api.nvim_set_current_win(source_win)
	end

	if vim.api.nvim_buf_is_valid(buf) then
		vim.api.nvim_buf_delete(buf, { force = true })
	end
end

---Opens an editable window for new content or a selection. On write, saves
---the edited content to the default or prompted destination.
---@param opts? MemoRefileOpts
---@return boolean
function M.create(opts)
	local source_win = vim.api.nvim_get_current_win()
	local source_buf = vim.api.nvim_get_current_buf()
	local source_changedtick = vim.api.nvim_buf_get_changedtick(source_buf)
	local lines, selected = selection.resolve(source_buf, opts)
	local has_selection = lines ~= nil and selected ~= nil and #lines > 0
	local config = vim.tbl_deep_extend("force", DEFAULTS, opts or {}) --[[@as RefileConfig]]

	local function source_changed()
		return not vim.api.nvim_buf_is_valid(source_buf)
			or vim.api.nvim_buf_get_changedtick(source_buf) ~= source_changedtick
	end

	local target_path = config.path or require("memo.config").refile_target or ""
	local prompt_path = config.path == nil and config.prompt_path
	if target_path == "" and not prompt_path then
		message.error("MemoRefile: a destination is required, or set g:memo_default_refile_target")
		return false
	end

	local source_path = vim.api.nvim_buf_get_name(source_buf)
	local source_file = source_path ~= "" and vim.fs.normalize(vim.fs.abspath(source_path)) or nil

	local target_label = prompt_path and "Refile" or (target_path ~= "" and target_path or "Refile")
	local name = ("MemoRefile://%s"):format(target_label)
	local buf, refile_win = create_refile_window(config, not prompt_path and target_path or nil, source_buf, name)
	local template = Template.for_buffer({
		template = config.template,
		bufnr = source_buf,
		selection = has_selection and selected or nil,
		source_line = vim.api.nvim_win_get_cursor(source_win)[1],
	})
	local initial_lines, cursor_pos = template:initial_content(has_selection and lines or nil)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, initial_lines)
	vim.api.nvim_win_set_cursor(refile_win, cursor_pos)
	vim.bo[buf].modified = false

	vim.api.nvim_create_autocmd("BufWriteCmd", {
		buffer = buf,
		callback = function()
			vim.api.nvim_exec_autocmds("BufWritePre", { buffer = buf, modeline = false })

			if has_selection and config.remove_from_source and source_changed() then
				message.defer_error("MemoRefile: source buffer changed; recreate the refile selection")
				return
			end

			local content = vim.api.nvim_buf_get_lines(buf, 0, -1, false)

			if table.concat(content, "\n"):gsub("%s+", "") == "" then
				message.warn("MemoRefile: empty content")
				return
			end

			if not has_selection and vim.deep_equal(content, initial_lines) then
				message.info("MemoRefile: no changes")
				close_refile(source_win, refile_win, buf)
				return
			end

			local target = resolve_target(target_path, prompt_path)

			if not target then
				return
			end

			local path = utils.resolve_note_path(target)

			if not path then
				return
			end

			local target_file = vim.fs.normalize(vim.fs.abspath(path))

			if has_selection and config.remove_from_source and source_file == target_file then
				message.defer_error("MemoRefile: destination must differ from the source buffer")
				return
			end

			if not utils.ensure_directories(vim.fs.dirname(path)) then
				return
			end

			if has_selection and config.remove_from_source and not vim.bo[source_buf].modifiable then
				message.defer_error("MemoRefile: source buffer is not modifiable")
				return
			end

			local saved, err = note_io.insert_lines(path, content, buf, {
				prepend = config.prepend,
				padding = config.padding,
				mode = config.encryption and config.encryption.mode,
				target_header = config.target_header,
				after = function()
					if has_selection and config.remove_from_source then
						if source_changed() then
							return false, "source changed while writing"
						end

						selection.delete_selection(source_buf, selected --[[@as MemoSelection]])
					end

					return true
				end,
			})

			if not saved then
				if err then
					message.defer_error("MemoRefile: %s", err)
				end
				return
			end

			local action = not has_selection and "Saved to" or (config.remove_from_source and "Moved to" or "Copied to")

			message.info("%s %s", action, path)
			vim.api.nvim_exec_autocmds("BufWritePost", { buffer = buf, modeline = false })

			close_refile(source_win, refile_win, buf)
		end,
	})

	return true
end
return M
