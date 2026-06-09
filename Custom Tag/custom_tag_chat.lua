-- CUSTOM TAG CHAT
--
-- Set your own tag:
-- /d --tag AC MOD --c 255, 0, 0
--
-- Set a tag for another player:
-- /d --tag AC MOD --c 255, 0, 0 --user PlayerName
--
-- Send a message:
-- /d hello

local MAX_TAG_SIZE = 24
local SPECTATOR_NAME_COLOR = "rgb(212,212,212)"

-- This table saves each player's tag.
-- The key is the player's user ID.
local savedTags = {}

-- These are the colors for player names.
local TEAM_NAME_COLORS = {
    red = "rgb(255,85,85)",
    blue = "rgb(85,170,255)",
    green = "rgb(85,255,127)",
    yellow = "rgb(255,255,85)",
    orange = "rgb(255,170,0)",
    pink = "rgb(255,85,170)",
    purple = "rgb(170,85,255)",
    cyan = "rgb(85,255,255)",
    brown = "rgb(170,85,0)",
    white = "rgb(255,255,255)",
    spectator = SPECTATOR_NAME_COLOR,
    spectators = SPECTATOR_NAME_COLOR,
}

-- Show the setup command to one player.
local function showSetupHelp(player)
    MessageService.sendError(
        player,
        "Pass the arguments before using /d <message>. Use: /d --tag <tag> --c r, g, b"
    )
end

-- Split a message into words.
-- Empty spaces are removed.
local function getWords(message)
    local splitMessage = string.split(message, " ")
    local words = {}

    for _, word in ipairs(splitMessage) do
        if word ~= nil and word ~= "" then
            words[#words + 1] = word
        end
    end

    return words
end

-- Join words back into one text value.
local function joinWords(words, firstWord, lastWord)
    local text = ""

    for wordNumber = firstWord, lastWord do
        local word = words[wordNumber]

        if word ~= nil and word ~= "" then
            if text ~= "" then
                text = text .. " "
            end

            text = text .. word
        end
    end

    return text
end

-- Find a command argument such as --tag, --c, or --user.
local function findArgument(words, argumentName)
    for wordNumber = 2, #words do
        local word = string.lower(words[wordNumber])

        if word == argumentName then
            return wordNumber
        end
    end

    return nil
end

-- Join text pieces with text between each piece.
-- This is used by the safe-text function below.
local function joinTextPieces(textPieces, textBetween)
    local finishedText = ""

    for pieceNumber, textPiece in ipairs(textPieces) do
        if pieceNumber > 1 then
            finishedText = finishedText .. textBetween
        end

        finishedText = finishedText .. textPiece
    end

    return finishedText
end

-- Replace one exact part of text.
local function replaceText(text, oldText, newText)
    local textPieces = string.split(text, oldText)
    return joinTextPieces(textPieces, newText)
end

-- Stop player text from changing the rich-text color code.
local function makeTextSafe(text)
    text = replaceText(text, "&", "&amp;")
    text = replaceText(text, "<", "&lt;")
    text = replaceText(text, ">", "&gt;")
    text = replaceText(text, "\"", "&quot;")

    return text
end

-- Read the three RGB numbers after --c.
-- Example: --c 255, 0, 0
local function readTagColor(words, colorArgumentNumber, userArgumentNumber)
    local lastColorWord = #words

    -- --user is the last argument.
    -- Color words stop before --user.
    if userArgumentNumber ~= nil then
        lastColorWord = userArgumentNumber - 1
    end

    local colorNumbers = {}

    for wordNumber = colorArgumentNumber + 1, lastColorWord do
        local numberParts = string.split(words[wordNumber], ",")

        for _, numberText in ipairs(numberParts) do
            if numberText ~= nil and numberText ~= "" then
                local numberValue = tonumber(numberText)

                if numberValue == nil then
                    return nil
                end

                colorNumbers[#colorNumbers + 1] = numberValue
            end
        end
    end

    if #colorNumbers ~= 3 then
        return nil
    end

    local red = colorNumbers[1]
    local green = colorNumbers[2]
    local blue = colorNumbers[3]

    if red < 0 or red > 255 then
        return nil
    end

    if green < 0 or green > 255 then
        return nil
    end

    if blue < 0 or blue > 255 then
        return nil
    end

    return "rgb(" .. red .. "," .. green .. "," .. blue .. ")"
end

-- Find a player by username or display name.
-- Capital letters do not matter.
local function findPlayer(playerName)
    local wantedName = string.lower(playerName)

    for _, player in ipairs(PlayerService.getPlayers()) do
        local username = string.lower(player.name)
        local displayName = string.lower(player.displayName)

        if username == wantedName or displayName == wantedName then
            return player
        end
    end

    return nil
end

-- Get the color for a player's name.
local function getPlayerNameColor(player)
    local team = TeamService.getTeam(player)

    -- A player with no team is a spectator.
    if team == nil or team.name == nil then
        return SPECTATOR_NAME_COLOR
    end

    local teamName = string.lower(team.name)
    local teamColor = TEAM_NAME_COLORS[teamName]

    -- Use white when the team name is not in the table.
    if teamColor == nil then
        return "rgb(255,255,255)"
    end

    return teamColor
end

-- Save a tag from the setup command.
local function setTag(commandPlayer, words)
    local tagArgument = findArgument(words, "--tag")
    local colorArgument = findArgument(words, "--c")
    local userArgument = findArgument(words, "--user")

    -- --tag and --c are always needed.
    if tagArgument == nil or colorArgument == nil then
        showSetupHelp(commandPlayer)
        return
    end

    -- The tag must be between --tag and --c.
    if colorArgument <= tagArgument + 1 then
        showSetupHelp(commandPlayer)
        return
    end

    -- --user is optional, but it must be the last argument.
    if userArgument ~= nil then
        if userArgument <= colorArgument + 1 or userArgument == #words then
            MessageService.sendError(
                commandPlayer,
                "Use --user at the end: --user <username/displayName>"
            )
            return
        end
    end

    local tagName = joinWords(words, tagArgument + 1, colorArgument - 1)

    if tagName == "" then
        showSetupHelp(commandPlayer)
        return
    end

    if #tagName > MAX_TAG_SIZE then
        MessageService.sendError(
            commandPlayer,
            "The tag is too long. The maximum is " .. MAX_TAG_SIZE .. " characters."
        )
        return
    end

    local tagColor = readTagColor(words, colorArgument, userArgument)

    if tagColor == nil then
        MessageService.sendError(
            commandPlayer,
            "The color is not valid. Use three numbers from 0 to 255: --c r, g, b"
        )
        return
    end

    -- Without --user, the command changes your own tag.
    -- (Default)
    local playerToChange = commandPlayer

    -- With --user, the command changes that player's tag.
    -- (Pass)
    if userArgument ~= nil then
        local playerName = joinWords(words, userArgument + 1, #words)
        playerToChange = findPlayer(playerName)

        if playerToChange == nil then
            MessageService.sendError(
                commandPlayer,
                "Player not found: " .. playerName
            )
            return
        end
    end

    savedTags[playerToChange.userId] = {
        tagName = tagName,
        tagColor = tagColor,
    }

    MessageService.sendInfo(
        commandPlayer,
        "Tag set to [" .. tagName .. "] for " .. playerToChange.displayName .. "."
    )

    -- Tell the other player when the person aka the host changes their tag.
    if playerToChange.userId ~= commandPlayer.userId then
        MessageService.sendInfo(
            playerToChange,
            "Your /d tag is now [" .. tagName .. "]."
        )
    end
end

-- Send one /d chat message.
local function sendTagChat(player, words)
    local playerTag = savedTags[player.userId]

    if playerTag == nil then
        showSetupHelp(player)
        return
    end

    local message = joinWords(words, 2, #words)

    if message == "" then
        MessageService.sendError(player, "Use: /d <message>")
        return
    end

    local safeTag = makeTextSafe(playerTag.tagName)
    local safeName = makeTextSafe(player.displayName)
    local safeMessage = makeTextSafe(message)
    local nameColor = getPlayerNameColor(player)

    local chatText =
        "<font color=\"" .. playerTag.tagColor .. "\">[" .. safeTag .. "]</font> " ..
        "<font color=\"" .. nameColor .. "\">" .. safeName .. "</font>: " ..
        safeMessage

    ChatService.sendMessage(chatText)
end

-- Read every player chat messages.
Events.PlayerChatted(function(event)
    if event.player == nil or event.message == nil then
        return
    end

    local words = getWords(event.message)

    -- Ignore normal chat messages.
    -- #words is the number of words inside the list/array.
    if #words == 0 or string.lower(words[1]) ~= "/d" then
        return
    end

    local hasTagArgument = findArgument(words, "--tag") ~= nil
    local hasColorArgument = findArgument(words, "--c") ~= nil
    local hasUserArgument = findArgument(words, "--user") ~= nil

    -- This is where the arguments are brought.
    if hasTagArgument or hasColorArgument or hasUserArgument then
        setTag(event.player, words)
        return
    end

    sendTagChat(event.player, words)
end)

Events.PlayerRemoving(function(event)
    if event.player ~= nil then
        savedTags[event.player.userId] = nil
    end
end)
