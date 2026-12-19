--!strict
-- Roblox chat opens with /, and / also jumps out of a skydive plane and opens the
-- parachute. While either needs it, the chat key moves to ' (as InputController does in
-- flight) and comes back afterwards. The chat window and its button work as usual.

local ChatKey = {}

local ALT = Enum.KeyCode.Quote
local held: { [string]: boolean } = {}
local saved: Enum.KeyCode? = nil

local function config(): any
	local ok, cfg = pcall(function()
		return game:GetService("TextChatService"):FindFirstChildOfClass("ChatInputBarConfiguration")
	end)
	return if ok then cfg else nil
end

function ChatKey.hold(who: string)
	if held[who] then
		return
	end
	if next(held) == nil then
		local cfg = config()
		if cfg then
			pcall(function()
				if cfg.KeyboardKeyCode ~= ALT then
					saved = cfg.KeyboardKeyCode
					cfg.KeyboardKeyCode = ALT
				else
					saved = nil -- (already moved: whoever moved it puts it back)
				end
			end)
		end
	end
	held[who] = true
end

function ChatKey.release(who: string)
	if not held[who] then
		return
	end
	held[who] = nil
	if next(held) == nil and saved then
		local cfg = config()
		local key = saved
		saved = nil
		if cfg then
			pcall(function()
				cfg.KeyboardKeyCode = key
			end)
		end
	end
end

return ChatKey
