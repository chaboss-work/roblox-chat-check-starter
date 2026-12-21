--[[
	Reason codes returned by ChatCheck and PlayerText, and the text to show players.
	Works on the server and the client:
		local Reasons = require(game.ReplicatedStorage.ChatCheck.Reasons)
		statusLabel.Text = Reasons.describe(result.reason, result.wait)

	Roblox's API answers only yes or no. It never says why chat is off, so these texts name the possible causes
	Roblox lists and never claim which one it was. Change the wording to fit your game.
]]

local Reasons = {}

Reasons.Text = {
	ok = "Saved.",
	-- ChatCheck
	chat_off = "Chat is off for this account, so other players can't see text you write. "
		.. "Roblox turns chat off without an age check, or through account settings or parental controls.",
	cannot_reach = "Roblox chat settings don't let your text reach this player (settings, age groups or a block).",
	not_in_server = "That player isn't in this server.",
	bad_player = "Something went wrong. Try again.",
	error = "Couldn't check chat permissions right now. Try again in a moment.",
	-- PlayerText
	cooldown = "One change per minute. Try again a bit later.",
	unknown_target = "You can't write there.",
	bad_type = "Type some text first.",
	empty = "Type some text first.",
	too_long = "That's too long.",
	filter_failed = "Couldn't check the text right now. Try again in a moment.",
}

-- `wait`: seconds left, from a "cooldown" result (result.wait).
function Reasons.describe(reason: string?, wait: number?): string
	if reason == "cooldown" and type(wait) == "number" then
		return string.format("One change per minute. Try again in %d s.", wait)
	end
	return Reasons.Text[reason or ""] or "Not saved."
end

return Reasons
