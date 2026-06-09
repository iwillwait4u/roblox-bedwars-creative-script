-- HIT REGISTER LEADERBOARD
--
-- Set the test time:
-- /time 15
--
-- Use the default 10 seconds:
-- /time
--
-- Use the ability button to begin.
-- Everyone will see: 3, 2, 1, HIT!
--
-- Variation is the average difference between hit gaps.
-- It is shown in milliseconds. A lower variation is better.

local DEFAULT_TIME = 10
local MAX_TIME = 300
local MAX_SAVED_ATTEMPTS = 10
local COUNTDOWN_TIME = 3
local RESTART_COOLDOWN = 3
local TIMER_STEP = 0.01
local BOARD_UPDATE_TIME = 0.10

local START_ABILITY_NAME = "start_hit_register"

local board = UIService.createLeaderboard()

local selectedTime = DEFAULT_TIME
local currentAttempt = nil
local countdownIsRunning = false
local restartIsOnCooldown = false

local savedAttempts = {}
local totalAttemptCount = 0
local loadedUserId = nil
local dataIsLoading = false
local pendingTimeCommands = {}

-- Make a save key for the new millisecond version.
-- This keeps old percentage scores away from the new scores.
local function getSaveKey(player)
    return "hit_register_ms_attempts_v2_" .. player.userId
end

-- Make a number show two decimal places.
local function showTwoDecimals(numberValue)
    local roundedNumber = math.floor(numberValue * 100 + 0.5)
    local wholeNumber = math.floor(roundedNumber / 100)
    local decimalNumber = roundedNumber - wholeNumber * 100

    if decimalNumber < 10 then
        return wholeNumber .. ".0" .. decimalNumber
    end

    return wholeNumber .. "." .. decimalNumber
end

-- Round a number to two decimal places.
local function roundTwoDecimals(numberValue)
    return math.floor(numberValue * 100 + 0.5) / 100
end

-- Calculate the average difference between all hit gaps.
-- Seconds are changed into milliseconds.
local function calculateVariationMs(hitGaps)
    if #hitGaps < 2 then
        return 0
    end

    local totalGap = 0

    for _, hitGap in ipairs(hitGaps) do
        totalGap = totalGap + hitGap
    end

    local averageGap = totalGap / #hitGaps
    local totalDifference = 0

    for _, hitGap in ipairs(hitGaps) do
        totalDifference = totalDifference + math.abs(hitGap - averageGap)
    end

    local averageDifference = totalDifference / #hitGaps
    return roundTwoDecimals(averageDifference * 1000)
end

-- Show the board before a test starts.
local function showReadyBoard()
    board:clear()
    board:addKey("TIME SET: " .. showTwoDecimals(selectedTime) .. " seconds", 3)
    board:addKey("USE THE START ABILITY", 2)
    board:addKey("LOWER VARIATION IS BETTER", 1)
end

-- Show the countdown on the board.
local function showCountdownBoard(numberLeft)
    board:clear()
    board:addKey("STARTING IN: " .. numberLeft, 3)
    board:addKey("TIME: " .. showTwoDecimals(selectedTime) .. " seconds", 2)
    board:addKey("GET READY", 1)
end

-- Show the three live rows.
local function showLiveBoard(attempt)
    board:clear()
    board:addKey("TIME: " .. math.ceil(attempt.timeLeft), 3)
    board:addKey("CURRENT HITS: " .. attempt.hits, 2)
    board:addKey("VARIATION: " .. showTwoDecimals(attempt.variationMs) .. " ms", 1)
end

-- Return true when attempt A should be above attempt B.
local function isBetterAttempt(attemptA, attemptB)
    -- A useful variation needs at least three hits.
    if attemptA.hasVariation and not attemptB.hasVariation then
        return true
    end

    if not attemptA.hasVariation and attemptB.hasVariation then
        return false
    end

    -- Lower millisecond variation is better.
    if attemptA.hasVariation and attemptB.hasVariation then
        if attemptA.variationMs < attemptB.variationMs then
            return true
        end

        if attemptA.variationMs > attemptB.variationMs then
            return false
        end
    end

    -- More hits wins when the variation is equal.
    if attemptA.hits > attemptB.hits then
        return true
    end

    if attemptA.hits < attemptB.hits then
        return false
    end

    return attemptA.attemptNumber < attemptB.attemptNumber
end

-- Sort attempts from best to worst.
-- This uses simple steps instead of table.sort.
local function sortAttempts(attempts)
    local sortedAttempts = {}

    for _, attempt in ipairs(attempts) do
        local newAttempt = {
            attemptNumber = attempt.attemptNumber,
            hits = attempt.hits,
            variationMs = attempt.variationMs,
            hasVariation = attempt.hasVariation,
            duration = attempt.duration,
        }

        local added = false

        for place = 1, #sortedAttempts do
            if isBetterAttempt(newAttempt, sortedAttempts[place]) then
                local movedAttempts = {}

                for oldPlace = place, #sortedAttempts do
                    movedAttempts[#movedAttempts + 1] = sortedAttempts[oldPlace]
                end

                sortedAttempts[place] = newAttempt

                for moveNumber, movedAttempt in ipairs(movedAttempts) do
                    sortedAttempts[place + moveNumber] = movedAttempt
                end

                added = true
                break
            end
        end

        if not added then
            sortedAttempts[#sortedAttempts + 1] = newAttempt
        end
    end

    return sortedAttempts
end

-- Keep only the best attempts.
local function keepBestAttempts()
    local sortedAttempts = sortAttempts(savedAttempts)
    savedAttempts = {}

    local amountToKeep = #sortedAttempts

    if amountToKeep > MAX_SAVED_ATTEMPTS then
        amountToKeep = MAX_SAVED_ATTEMPTS
    end

    for place = 1, amountToKeep do
        savedAttempts[#savedAttempts + 1] = sortedAttempts[place]
    end
end

-- Show saved attempts after a test ends.
local function showAttemptBoard()
    board:clear()

    if #savedAttempts == 0 then
        board:addKey("Use the start ability", 2)
        board:addKey("Default time: " .. DEFAULT_TIME .. " seconds", 1)
        return
    end

    local sortedAttempts = sortAttempts(savedAttempts)
    local rankScore = #sortedAttempts

    for _, attempt in ipairs(sortedAttempts) do
        local rowText =
            "Attempt #" .. attempt.attemptNumber ..
            " | Hits: " .. attempt.hits ..
            " | Variation: " .. showTwoDecimals(attempt.variationMs) .. " ms"

        board:addKey(rowText, rankScore)
        rankScore = rankScore - 1
    end
end

-- Save all attempt data for the host.
local function saveAttemptData(player)
    local saveData = {
        totalAttemptCount = totalAttemptCount,
        attempts = savedAttempts,
    }

    local saveWorked = DataStoreService.setAsync(getSaveKey(player), saveData)

    if not saveWorked then
        MessageService.sendError(player, "The attempt could not be saved.")
    end
end

-- Load old attempts for the host.
local function loadAttemptData(player)
    if loadedUserId == player.userId then
        return
    end

    if dataIsLoading then
        return
    end

    dataIsLoading = true

    local savedData = DataStoreService.getAsync(getSaveKey(player))

    savedAttempts = {}
    totalAttemptCount = 0

    if savedData ~= nil then
        if savedData.totalAttemptCount ~= nil then
            totalAttemptCount = savedData.totalAttemptCount
        end

        if savedData.attempts ~= nil then
            for _, attempt in ipairs(savedData.attempts) do
                if
                    attempt.attemptNumber ~= nil and
                    attempt.hits ~= nil and
                    attempt.variationMs ~= nil
                then
                    savedAttempts[#savedAttempts + 1] = {
                        attemptNumber = attempt.attemptNumber,
                        hits = attempt.hits,
                        variationMs = attempt.variationMs,
                        hasVariation = attempt.hasVariation == true,
                        duration = attempt.duration or DEFAULT_TIME,
                    }
                end
            end
        end
    end

    keepBestAttempts()
    loadedUserId = player.userId
    dataIsLoading = false
    showAttemptBoard()
end

-- Finish one test and save its result.
local function finishAttempt(attempt)
    if currentAttempt ~= attempt then
        return
    end

    currentAttempt = nil
    restartIsOnCooldown = true
    totalAttemptCount = totalAttemptCount + 1

    local finishedAttempt = {
        attemptNumber = totalAttemptCount,
        hits = attempt.hits,
        variationMs = attempt.variationMs,
        hasVariation = attempt.hasVariation,
        duration = attempt.duration,
    }

    savedAttempts[#savedAttempts + 1] = finishedAttempt
    keepBestAttempts()
    showAttemptBoard()

    MessageService.sendInfo(
        attempt.player,
        "Attempt #" .. finishedAttempt.attemptNumber ..
        " finished. Hits: " .. finishedAttempt.hits ..
        ", Variation: " .. showTwoDecimals(finishedAttempt.variationMs) .. " ms."
    )

    task.spawn(function()
        saveAttemptData(attempt.player)
    end)

    task.delay(RESTART_COOLDOWN, function()
        restartIsOnCooldown = false

        if currentAttempt == nil and not countdownIsRunning then
            MessageService.sendInfo(
                attempt.player,
                "Ready. Use the ability button to start again."
            )
        end
    end)
end

-- Run the timer for one test.
local function runAttempt(attempt)
    local timeSinceBoardUpdate = 0

    showLiveBoard(attempt)

    while currentAttempt == attempt and attempt.timeLeft > 0 do
        local realWaitTime = task.wait(TIMER_STEP)

        attempt.elapsedTime = attempt.elapsedTime + realWaitTime
        attempt.timeLeft = attempt.duration - attempt.elapsedTime

        if attempt.timeLeft < 0 then
            attempt.timeLeft = 0
        end

        timeSinceBoardUpdate = timeSinceBoardUpdate + realWaitTime

        if timeSinceBoardUpdate >= BOARD_UPDATE_TIME then
            showLiveBoard(attempt)
            timeSinceBoardUpdate = 0
        end
    end

    attempt.timeLeft = 0
    showLiveBoard(attempt)
    finishAttempt(attempt)
end

-- Start the test when the countdown says HIT.
local function startAttempt(player)
    local newAttempt = {
        player = player,
        duration = selectedTime,
        timeLeft = selectedTime,
        elapsedTime = 0,
        hits = 0,
        variationMs = 0,
        hasVariation = false,
        lastHitTime = nil,
        hitGaps = {},
    }

    currentAttempt = newAttempt

    MessageService.broadcast("HIT!")

    task.spawn(function()
        runAttempt(newAttempt)
    end)
end

-- Show 3, 2, 1 before the test begins.
local function runStartCountdown(player)
    while dataIsLoading do
        task.wait(0.05)
    end

    loadAttemptData(player)

    for numberLeft = COUNTDOWN_TIME, 1, -1 do
        showCountdownBoard(numberLeft)
        MessageService.broadcast("" .. numberLeft)
        task.wait(1)
    end

    countdownIsRunning = false
    startAttempt(player)
end

-- Try to start from the ability button.
local function requestStart(player)
    local host = MatchService.getHost()

    if host == nil or host.userId ~= player.userId then
        MessageService.sendError(player, "Only the host can start the hit test.")
        return false
    end

    if countdownIsRunning or currentAttempt ~= nil then
        MessageService.sendError(player, "A hit test is already running.")
        return false
    end

    if restartIsOnCooldown then
        MessageService.sendError(player, "Wait for the 3 second cooldown.")
        return false
    end

    countdownIsRunning = true

    task.spawn(function()
        runStartCountdown(player)
    end)

    return true
end

-- Read the /time command.
local function handleTimeCommand(player, message)
    local words = string.split(message, " ")

    if #words == 0 or string.lower(words[1]) ~= "/time" then
        return
    end

    local host = MatchService.getHost()

    if host == nil or host.userId ~= player.userId then
        MessageService.sendError(player, "Only the host can use /time.")
        return
    end

    if countdownIsRunning or currentAttempt ~= nil then
        MessageService.sendError(player, "Wait until the current hit test is done.")
        return
    end

    local duration = DEFAULT_TIME

    if words[2] ~= nil and words[2] ~= "" then
        duration = tonumber(words[2])
    end

    if duration == nil or duration < 1 or duration > MAX_TIME then
        MessageService.sendError(
            player,
            "Time must be from 1 to " .. MAX_TIME .. " seconds."
        )
        return
    end

    selectedTime = duration
    showReadyBoard()

    MessageService.sendInfo(
        player,
        "Time set to " .. showTwoDecimals(selectedTime) ..
        " seconds. Use the ability button to start."
    )
end

-- Count a valid hit from the active player.
local function countHit(event)
    local attempt = currentAttempt

    if attempt == nil then
        return
    end

    if event.cancelled or event.damage == nil or event.damage <= 0 then
        return
    end

    if event.fromEntity == nil or event.entity == nil then
        return
    end

    if event.fromEntity == event.entity then
        return
    end

    local attackingPlayer = event.fromEntity:getPlayer()

    if attackingPlayer == nil or attackingPlayer.userId ~= attempt.player.userId then
        return
    end

    attempt.hits = attempt.hits + 1

    if attempt.lastHitTime ~= nil then
        local hitGap = attempt.elapsedTime - attempt.lastHitTime

        if hitGap > 0 then
            attempt.hitGaps[#attempt.hitGaps + 1] = hitGap
            attempt.variationMs = calculateVariationMs(attempt.hitGaps)

            if #attempt.hitGaps >= 2 then
                attempt.hasVariation = true
            end
        end
    end

    attempt.lastHitTime = attempt.elapsedTime
    showLiveBoard(attempt)
end

-- Process chat commands outside the chat event.
task.spawn(function()
    while true do
        task.wait(0.05)

        local nextCommand = pendingTimeCommands[1]

        if nextCommand ~= nil then
            for commandNumber = 2, #pendingTimeCommands do
                pendingTimeCommands[commandNumber - 1] = pendingTimeCommands[commandNumber]
            end

            pendingTimeCommands[#pendingTimeCommands] = nil
            handleTimeCommand(nextCommand.player, nextCommand.message)
        end
    end
end)

-- Create the ability button once.
AbilityService.createAbility(START_ABILITY_NAME, "MiscPrimary", {
    maxProgress = 1,
    progressPerUse = 1,
})

-- Load the host and give the host the ability button.
task.spawn(function()
    local host = MatchService.getHost()

    while host == nil do
        task.wait(1)
        host = MatchService.getHost()
    end

    AbilityService.enableAbility(host, START_ABILITY_NAME, RESTART_COOLDOWN)
    loadAttemptData(host)

    MessageService.sendInfo(
        host,
        "Hit test ready. Use the ability button. Default time: " ..
        DEFAULT_TIME .. " seconds."
    )
end)

Events.EntityDamage(function(event)
    countHit(event)
end)

-- Save chat commands for the background command loop.
Events.PlayerChatted(function(event)
    if event.player == nil or event.message == nil then
        return
    end

    pendingTimeCommands[#pendingTimeCommands + 1] = {
        player = event.player,
        message = event.message,
    }
end)

-- Start from the custom ability button.
Events.UseAbility(function(event)
    if event.abilityName ~= START_ABILITY_NAME then
        return
    end

    local player = event.entity:getPlayer()

    if player == nil or not requestStart(player) then
        event.cancelled = true
    end
end)
