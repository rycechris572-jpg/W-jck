-- Wjjck💣: auto block for M1s and the side dash M1.

-- Check for table that is shared between executions.
if not shared then
	return warn("No shared, no script.")
end

-- Put a previous run away before anything else.
if shared.Wjjck then
	pcall(shared.Wjjck.detach)
end

-- Services.
local playersService = game:GetService("Players")
local runService = game:GetService("RunService")
local userInputService = game:GetService("UserInputService")
local httpService = game:GetService("HttpService")
local coreGui = game:GetService("CoreGui")
local tweenService = game:GetService("TweenService")
local statsService = game:GetService("Stats")

-- Constants.
local CONFIG_FOLDER = "wjjck"
local CONFIG_FILE = CONFIG_FOLDER .. "/config.json"

-- Dashes are known by animation id; an M1 is any short one shot action animation that is not listed here.
local DASH_TYPES = {
	["10480793962"] = "SIDE",
	["10480796021"] = "SIDE",
	["10491993682"] = "BACK",
	["10479335397"] = "FRONT",
}
-- A shove and a consecutive string have their own animations and their own answers.
local SHOVE_ID = "10471336737"
local CONSEC_ID = "10466974800"
-- Tested best at 10 studs for both.
local SHOVE_RANGE = 10
local CONSEC_RANGE = 10
-- The guard comes off this long before the string ends, so the last hit can be punished.
local CONSEC_RELEASE_LEAD = 0.12
local NOT_M1 = {
	["10466974800"] = true,
	["10471336737"] = true,
}
-- Uppercuts are blocked like swings, with a longer window since they wind up slower.
local UPPER_IDS = {
	["10503381238"] = true,
	["13379003796"] = true,
}
local ACTION_PRIORITIES = {
	[Enum.AnimationPriority.Action] = true,
	[Enum.AnimationPriority.Action2] = true,
	[Enum.AnimationPriority.Action3] = true,
	[Enum.AnimationPriority.Action4] = true,
}
local BLOCK_KEY = Enum.KeyCode.F
local BLOCK_MAX_LENGTH = 1.0
-- A dash this fast is never answered as a swing.
local DASH_SPEED = 30
-- A side dash is answerable for this long after it was first seen, while it waits for the zone or the delay.
local SIDE_ANSWER_WINDOW = 0.6
local SIDE_BURST_SPEED = 36
local SIDE_SIDEWAYS = 0.65
-- A side dash is only answered once the dasher is seen moving this fast, and this much sideways to how they faced.
local SIDE_CONFIRM_SPEED = 20
local SIDE_CONFIRM_SIDEWAYS = 0.5
-- A side dash animation this young is its own proof: it is answered on the frame it is seen, without waiting for
-- the movement to confirm it. An older one (a poll that found it late) still has to be confirmed by movement.
local SIDE_FRESH = 0.12
-- Someone who just got up can dash at once, so a side dash only ignores them this long after a knockdown.
local SIDE_GRACE = 0.15
local FLAT = Vector3.new(1, 0, 1)
-- How long block is let go before an M1 that has to break through it. 0 sends the release and the click in the
-- same frame, in order. If M1s through block stop landing on your connection, try 0.012.
local M1_AFTER_RELEASE = 0
-- An M1 from this close is always answered, whichever way they face: swings turn and lunge onto their target.
local BLOCK_CLOSE_RANGE = 7
-- A back dash cancel is answered inside 15 studs, with no delay. Tested; there is no slider for either.
local BDC_RANGE = 15
-- A back dash is a cancel when it comes this soon after a move of theirs: an M1, a skill, anything that swings.
local BDC_AFTER_MOVE = 0.8
-- A back dash stays answerable this long after it was seen, while it is out of range or still turning.
local BDC_ANSWER_WINDOW = 0.35

local DEFAULTS = {
	autoBlock = true,
	keyAutoBlock = "None",
	blockRange = 12,
	blockAim = 55,
	sideDashLength = 1,
	frontDashLength = 1,
	backDashLength = 1,
	shoveM1 = true,
	keyShoveM1 = "None",
	shoveDelay = 50,
	consecBlock = true,
	keyConsecBlock = "None",
	consecChance = 100,
	sideM1 = true,
	keySideM1 = "None",
	sideMovement = false,
	bdcM1 = true,
	keyBdcM1 = "None",
	closeMode = true,
	closeRange = 15,
	closeDelay = 0,
	farMode = true,
	farRange = 40,
	farDelay = 0,
	keyMenu = "RightShift",
	whitelistOn = true,
	whitelistFriends = true,
	whitelist = {},
	lastTab = "Combat",
}

local COLORS = {
	bg = Color3.fromRGB(11, 11, 13),
	panel = Color3.fromRGB(20, 20, 23),
	side = Color3.fromRGB(13, 13, 15),
	field = Color3.fromRGB(26, 26, 30),
	line = Color3.fromRGB(44, 44, 50),
	ink = Color3.fromRGB(250, 245, 247),
	accent = Color3.fromRGB(190, 120, 144),
	accentDark = Color3.fromRGB(232, 176, 196),
	text = Color3.fromRGB(224, 224, 228),
	dim = Color3.fromRGB(140, 140, 150),
	off = Color3.fromRGB(36, 36, 42),
}

-- State.
local localPlayer = playersService.LocalPlayer
local Wjjck = {}
local Settings = {}
local Config = { dirty = false, changedAt = 0 }
local Block = { down = false, untilAt = 0, pausedUntil = 0 }
local Input = { lastM1 = 0 }
local Combat = {
	enemies = {},
	active = {},
	seen = setmetatable({}, { __mode = "k" }),
	ping = 60,
	jitter = 0,
	pingAt = 0,
	pollAt = 0,
	ownSwingAt = 0,
	-- The last few M1s seen, so a hit that lands can be matched to the swing that threw it.
	recent = {},
	-- Animation id to the second its swing was seen to hit, learned from hits taken.
	learned = {},
	selfConnections = {},
	selfToken = 0,
	stats = { swings = 0, blocked = 0, sideM1 = 0, shove = 0, consec = 0, bdc = 0 },
}
-- Players the modules leave alone; Settings.whitelist maps a user id to the name it was added under.
local Whitelist = { friends = {}, pending = {}, listed = nil, server = nil, signature = "" }
local Gui = { refreshers = {}, gates = {}, stats = {}, pages = {}, tabs = {}, orders = setmetatable({}, { __mode = "k" }) }
local connections = {}
local remoteCache = nil

for key, value in pairs(DEFAULTS) do
	Settings[key] = value
end
Settings.whitelist = {}

---Redraw the whitelist lists on the next tick; replaced once the window exists.
function Whitelist.refresh()
	Whitelist.signature = ""
end

---Connect a signal and remember it so detach can drop it.
---@param signal RBXScriptSignal
---@param callback function
---@return RBXScriptConnection
local function connect(signal, callback)
	local connection = signal:Connect(callback)
	table.insert(connections, connection)
	return connection
end

---Print a debug line when shared.WjjckDebug is set.
---@param text string
local function log(text)
	if shared.WjjckDebug then
		print("[wjjck] " .. text)
	end
end

-- Config.

---Read the saved settings; only keys of the same type are taken.
function Config.load()
	if not (isfile and readfile and isfile(CONFIG_FILE)) then
		return
	end

	local ok, data = pcall(function()
		return httpService:JSONDecode(readfile(CONFIG_FILE))
	end)
	if not ok or type(data) ~= "table" then
		return
	end

	for key, default in pairs(DEFAULTS) do
		if type(data[key]) == type(default) then
			Settings[key] = data[key]
		end
	end
end

---Write the settings to disk.
function Config.save()
	if not (writefile and makefolder) then
		return
	end

	pcall(makefolder, CONFIG_FOLDER)
	pcall(writefile, CONFIG_FILE, httpService:JSONEncode(Settings))
end

---Save soon; changes made in a burst are written once.
function Config.queue()
	Config.dirty = true
	Config.changedAt = os.clock()
end

-- Helpers.

---Seconds the server is ahead of what we see.
---@return number
local function pingLead()
	-- A jumpy connection widens the lead: the average alone is late to a spike.
	return math.clamp((Combat.ping + Combat.jitter) / 2000, 0, 0.25)
end

---Our root and humanoid while we are alive.
---@return BasePart?, Humanoid?
local function getMe()
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and root and humanoid.Health > 0 then
		return root, humanoid
	end

	return nil, nil
end

---The Communicate remote under our character.
---@return RemoteEvent?
local function getRemote()
	local character = localPlayer.Character
	if remoteCache and remoteCache.Parent and character and remoteCache:IsDescendantOf(character) then
		return remoteCache
	end

	remoteCache = nil
	local found = character and character:FindFirstChild("Communicate", true)
	if found and found:IsA("RemoteEvent") then
		remoteCache = found
	end

	return remoteCache
end

---Flat speed of a part.
---@param root BasePart
---@return number
local function flatSpeed(root)
	return (root.AssemblyLinearVelocity * FLAT).Magnitude
end

---Numeric id of a track's animation.
---@param track AnimationTrack
---@return string?
local function trackId(track)
	local animation = track.Animation
	return animation and string.match(animation.AnimationId, "%d+") or nil
end

-- Block.

---Whether our own character is knocked down or ragdolled; block is not held then.
---@return boolean
function Block.selfDown()
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false
	end

	local state = humanoid:GetState()
	return humanoid.PlatformStand
		or state == Enum.HumanoidStateType.Ragdoll
		or state == Enum.HumanoidStateType.FallingDown
		or state == Enum.HumanoidStateType.GettingUp
		or state == Enum.HumanoidStateType.Physics
		or character:FindFirstChild("Ragdoll") ~= nil
end

---Press or release block through the remote.
---@param want boolean
local function sendBlock(want)
	local remote = getRemote()
	if remote then
		remote:FireServer({ Goal = want and "KeyPress" or "KeyRelease", Key = BLOCK_KEY })
	end
end

---Hold block for at least this long; overlapping requests extend it.
---@param duration number
---@return number Deadline of the hold.
function Block.request(duration)
	Block.untilAt = math.max(Block.untilAt, os.clock() + duration)
	Block.update()
	return Block.untilAt
end

---Cut a hold short, only if nothing later extended it.
---@param deadline number?
function Block.cut(deadline)
	if deadline and Block.untilAt == deadline then
		Block.untilAt = 0
		Block.update()
	end
end

---Bring a hold forward, only if nothing later extended it.
---@param deadline number
---@param newDeadline number
---@return number The deadline the hold has now.
function Block.trim(deadline, newDeadline)
	if Block.untilAt == deadline and newDeadline < deadline then
		Block.untilAt = newDeadline
		return newDeadline
	end

	return deadline
end

---Let go of block for a moment; the hold comes back after the pause if it is still wanted.
---@param seconds number
function Block.pause(seconds)
	Block.pausedUntil = os.clock() + seconds
	Block.update()
end

---Press or release the key so it matches what is wanted right now.
function Block.update()
	local now = os.clock()
	local want = now < Block.untilAt and now >= Block.pausedUntil and not Block.selfDown()
	if want ~= Block.down then
		Block.down = want
		sendBlock(want)
	end
end

---Forget every hold and release the key.
function Block.reset()
	Block.untilAt = 0
	Block.pausedUntil = 0
	if Block.down then
		Block.down = false
		sendBlock(false)
	end
end

-- Input.

---Click M1 through the remote.
---@return boolean
function Input.m1()
	local remote = getRemote()
	if not remote then
		return false
	end

	Input.lastM1 = os.clock()
	remote:FireServer({ Goal = "LeftClick", Mobile = true })
	task.delay(0.06, function()
		local current = getRemote()
		if current then
			current:FireServer({ Goal = "LeftClickRelease", Mobile = true })
		end
	end)

	return true
end

---M1 that works even while blocking: block is released first, so the click is never eaten by it. Without
---block up the click goes out in the same call, with no wait at all.
---@return boolean
function Input.m1Break()
	if os.clock() - Input.lastM1 < 0.12 then
		return false
	end

	local blocking = Block.down or userInputService:IsKeyDown(BLOCK_KEY)
	-- Our own hold releases itself in pause; a block held by hand needs the release sent.
	local tracked = Block.down
	Block.pause(0.25)
	if not tracked then
		sendBlock(false)
	end

	if not blocking then
		return Input.m1()
	end

	if M1_AFTER_RELEASE <= 0 then
		Input.m1()
	else
		Input.lastM1 = os.clock()
		task.delay(M1_AFTER_RELEASE, function()
			Input.lastM1 = 0
			Input.m1()
		end)
	end

	task.delay(0.26, function()
		Block.update()
		if not Block.down and userInputService:IsKeyDown(BLOCK_KEY) then
			sendBlock(true)
		end
	end)

	return true
end

-- Combat.

---What an animation of an enemy is: SIDE for a side dash, M1 for a swing, nil for the rest. An M1 is any
---short one shot action animation, so every swing of a combo counts, whatever its id.
---@param track AnimationTrack
---@param id string?
---@return string?
local function classify(track, id)
	if id and DASH_TYPES[id] then
		if DASH_TYPES[id] == "SIDE" then
			return "SIDE"
		end

		return DASH_TYPES[id] == "BACK" and "BDC" or nil
	end

	if id == SHOVE_ID then
		return "SHOVE"
	end

	if id == CONSEC_ID then
		return "CONSEC"
	end

	if id and UPPER_IDS[id] then
		return "UPPER"
	end

	if id and NOT_M1[id] then
		return nil
	end

	if track.Looped or track.Length <= 0.1 or track.Length > BLOCK_MAX_LENGTH then
		return nil
	end

	return ACTION_PRIORITIES[track.Priority] and "M1" or nil
end

---One reading of an enemy against us.
---@param record table
---@param myRoot BasePart
---@return table
function Combat.read(record, myRoot)
	local root = record.root
	local offset = (myRoot.Position - root.Position) * FLAT
	local distance = offset.Magnitude
	local toUs = distance > 0.01 and offset.Unit or Vector3.zero
	local look = root.CFrame.LookVector * FLAT
	local dot = look.Magnitude > 0.01 and look.Unit:Dot(toUs) or 0
	local relative = (root.AssemblyLinearVelocity - myRoot.AssemblyLinearVelocity) * FLAT
	local closing = relative:Dot(toUs)

	return {
		distance = distance,
		dot = dot,
		closing = closing,
		-- Where the gap will be when our answer lands, not where it is now.
		landing = math.min(distance, distance - math.max(closing, 0) * (pingLead() + 0.05)),
	}
end

---Whether an enemy is knocked down, ragdolled or just hurt: what they do then is not an attack.
---@param record table
---@param now number
---@param grace number? How long after getting up it still counts, a second by default.
---@return boolean
function Combat.downed(record, now, grace)
	local humanoid = record.humanoid
	local state = humanoid:GetState()
	if humanoid.PlatformStand or state == Enum.HumanoidStateType.Ragdoll or state == Enum.HumanoidStateType.FallingDown or state == Enum.HumanoidStateType.GettingUp then
		record.downAt = now
	end

	return now - (record.downAt or 0) < (grace or 1.0)
end

---Whether a swing is meant for us: nobody else stands clearly nearer and more directly in front of the attacker.
---@param record table
---@param myRoot BasePart
---@param r table
---@return boolean
function Combat.targetsUs(record, myRoot, r)
	local look = record.root.CFrame.LookVector * FLAT
	if look.Magnitude < 0.01 then
		return true
	end

	look = look.Unit
	local cone = math.cos(math.rad(Settings.blockAim))
	for _, other in pairs(Combat.enemies) do
		if other ~= record and other.alive and other.root.Parent then
			local offset = (other.root.Position - record.root.Position) * FLAT
			local distance = offset.Magnitude
			if distance > 0.5 and distance < r.distance * 0.6 then
				local dot = look:Dot(offset.Unit)
				if dot >= cone and dot > r.dot + 0.1 then
					return false
				end
			end
		end
	end

	return true
end

---We lost health: when it was a swing we had no block up for, learn when that animation lands.
---@param now number
function Combat.onHurt(now)
	if Block.down then
		return
	end

	for index = #Combat.recent, 1, -1 do
		local item = Combat.recent[index]
		if now - item.at < 0.8 and (item.entry.distance or math.huge) <= 16 then
			if item.id then
				-- Seconds into the animation when the hit landed, smoothed so one odd hit does not rule.
				local landed = math.clamp(now - item.at + item.t0, 0.08, 0.9)
				local known = Combat.learned[item.id]
				Combat.learned[item.id] = known and (known * 0.6 + landed * 0.4) or landed
				log(string.format("%s lands %.0f ms into its swing", item.id, Combat.learned[item.id] * 1000))
			end

			return
		end
	end
end

-- Auto block: M1s and uppercuts.

---Judge one swing; true when it is finished with.
---@param entry table
---@param now number
---@param myRoot BasePart
---@return boolean
function Combat.blockStep(entry, now, myRoot)
	local record = entry.record
	if not Settings.autoBlock then
		return true
	end

	if entry.holding then
		if now >= entry.blockEnd then
			return true
		end

		-- A swing that was cancelled, or an attacker that was knocked down, no longer needs the guard.
		local track = entry.track
		if (track and not track.IsPlaying and now - entry.startedAt > 0.08) or Combat.downed(record, now, 0.35) then
			entry.blockEnd = Block.trim(entry.blockEnd, now + pingLead() + 0.06)
		end

		return false
	end

	-- A swing that has not been decided by the time it is over has been and gone.
	local elapsed = now - entry.startedAt
	if elapsed > math.min(entry.length, entry.kind == "UPPER" and 1.0 or 0.6) or Combat.downed(record, now, 0.35) then
		return true
	end

	local r = Combat.read(record, myRoot)
	entry.distance = r.distance

	-- A swing from someone dashing is a dash, unless it comes straight at us: that is a hook, and it hits.
	if entry.kind == "M1" and flatSpeed(record.root) >= DASH_SPEED and r.closing <= 8 then
		return true
	end

	-- Out of range: it may still close in while the swing winds up, so it is judged again next frame.
	if r.landing > Settings.blockRange then
		return false
	end

	-- Close in, a swing finds us whichever way they face; further out the aim cone decides.
	if r.dot < math.cos(math.rad(Settings.blockAim)) and r.distance > BLOCK_CLOSE_RANGE then
		return false
	end

	if not Combat.targetsUs(record, myRoot, r) then
		return false
	end

	-- Hold until the swing has landed: the second it was seen to hit when known, the rest of the swing
	-- otherwise, and a beat for the ping either way.
	local passed = elapsed + entry.t0
	local landed = entry.id and Combat.learned[entry.id]
	local hold
	if landed then
		hold = math.max(landed - passed, 0) + 0.18
	else
		hold = math.clamp(entry.length - passed, 0.3, entry.kind == "UPPER" and 1.0 or 0.7)
	end

	entry.blockEnd = Block.request(hold + pingLead())
	entry.holding = true
	Combat.stats.blocked = Combat.stats.blocked + 1
	return false
end

-- Shove M1 and consecutive block.

---Answer a shove: an M1 after the delay, through block if it is up.
---@param entry table
---@param now number
---@param myRoot BasePart
---@return boolean
function Combat.shoveStep(entry, now, myRoot)
	local record = entry.record
	local elapsed = now - entry.startedAt
	if not Settings.shoveM1 or elapsed > entry.length or Combat.downed(record, now) then
		return true
	end

	local r = Combat.read(record, myRoot)
	if r.landing > SHOVE_RANGE or r.dot < 0.5 then
		return false
	end

	if elapsed < Settings.shoveDelay / 1000 then
		return false
	end

	-- m1Break lets go of block first, so the click lands even while guarding.
	if Input.m1Break() then
		Combat.stats.shove = Combat.stats.shove + 1
		return true
	end

	return false
end

---Consecutive punches thrown at us: block at once, and let go early so the last hit can be punished.
---@param entry table
---@param now number
---@param myRoot BasePart
---@return boolean
function Combat.consecStep(entry, now, myRoot)
	local record = entry.record
	if not Settings.consecBlock then
		return true
	end

	if entry.holding then
		-- Returning true lets the frame loop cut the hold, unless something else extended it meanwhile.
		return now >= entry.releaseAt
	end

	local elapsed = now - entry.startedAt
	if elapsed > entry.length or Combat.downed(record, now) then
		return true
	end

	local r = Combat.read(record, myRoot)
	if r.landing > CONSEC_RANGE or r.dot < 0.3 then
		return false
	end

	-- The chance is rolled once per string, on the first frame it is in range.
	if entry.rolled == nil then
		entry.rolled = math.random() * 100 < Settings.consecChance
	end

	if not entry.rolled then
		return true
	end

	local releaseAt = entry.startedAt + (entry.length - entry.t0) - CONSEC_RELEASE_LEAD
	if releaseAt <= now then
		return true
	end

	entry.releaseAt = releaseAt
	entry.holding = true
	-- Only a hold this one extended is its own to cut; a longer hold from the auto block stays.
	local before = Block.untilAt
	local deadline = Block.request(releaseAt - now)
	entry.blockEnd = deadline > before and deadline or nil
	Combat.stats.consec = Combat.stats.consec + 1
	return false
end

---Judge one tracked animation by its kind; true when it is finished with.
---@param entry table
---@param now number
---@param myRoot BasePart
---@return boolean
function Combat.stepEntry(entry, now, myRoot)
	if entry.kind == "SIDE" then
		return Combat.sideStep(entry, now, myRoot)
	elseif entry.kind == "SHOVE" then
		return Combat.shoveStep(entry, now, myRoot)
	elseif entry.kind == "CONSEC" then
		return Combat.consecStep(entry, now, myRoot)
	elseif entry.kind == "BDC" then
		return Combat.bdcStep(entry, now, myRoot)
	end

	return Combat.blockStep(entry, now, myRoot)
end

-- BDC M1.

---A back dash was seen: when it follows a move of theirs it is a back dash cancel, and is answered on this very
---frame. A back dash with no move before it is just a retreat and is left alone.
---@param record table
---@param now number
function Combat.startBdc(record, now)
	if not Settings.bdcM1 or now - (record.bdcAt or 0) < 0.4 or now - (record.moveAt or -math.huge) > BDC_AFTER_MOVE then
		return
	end

	if Combat.downed(record, now) then
		return
	end

	local myRoot = getMe()
	if not myRoot then
		return
	end

	record.bdcAt = now
	local entry = { kind = "BDC", record = record, detectedAt = now }
	if not Combat.bdcStep(entry, now, myRoot) then
		table.insert(Combat.active, entry)
	end
end

---Judge one back dash cancel; true when it is finished with. The M1 goes out on the first frame they are inside
---the range, with no delay.
---@param entry table
---@param now number
---@param myRoot BasePart
---@return boolean
function Combat.bdcStep(entry, now, myRoot)
	local record = entry.record
	if not Settings.bdcM1 or now - entry.detectedAt > BDC_ANSWER_WINDOW or Block.selfDown() then
		return true
	end

	local r = Combat.read(record, myRoot)
	if math.min(r.distance, r.landing) > BDC_RANGE then
		return false
	end

	-- We already swung, by hand or from an earlier answer: another M1 now would only be a stray one.
	if now - Input.lastM1 < 0.3 or now - Combat.ownSwingAt < 0.25 then
		return true
	end

	if Input.m1Break() then
		Combat.stats.bdc = Combat.stats.bdc + 1
		log(string.format("%s back dash: M1 after %.0f ms, d=%.1f", record.character.Name, (now - entry.detectedAt) * 1000, r.distance))
	end

	return true
end

-- Side dash M1.

---Which zone a gap falls in: close mode wins where both reach.
---@param reach number
---@return number?, string?
local function pickZone(reach)
	if Settings.closeMode and reach <= Settings.closeRange then
		return Settings.closeDelay, "close"
	end

	if Settings.farMode and reach <= Settings.farRange then
		return Settings.farDelay, "far"
	end

	return nil, nil
end

---A side dash was seen, by its animation or by its movement: answer it on this very frame when it qualifies.
---@param record table
---@param now number
---@param source string
---@param fresh boolean? True when the dash only just began, so the animation alone is believed.
---@param began number? When the dash animation really started.
function Combat.startSide(record, now, source, fresh, began)
	if not Settings.sideM1 or now - (record.sideAt or 0) < 0.3 or Combat.downed(record, now, SIDE_GRACE) then
		return
	end

	local myRoot = getMe()
	if not myRoot then
		return
	end

	record.sideAt = now
	local entry = {
		kind = "SIDE",
		record = record,
		detectedAt = now,
		startedAt = began or now,
		source = source,
		-- A fresh animation, or a burst already measured at dash speed, needs no further proof.
		confirmed = fresh == true or source == "movement",
		-- Which way was their right side when the dash began: a real side dash moves along it.
		right = record.root.CFrame.RightVector * FLAT,
		-- They were facing us just before the dash, so it was thrown at us even if they turn mid dash.
		aimed = record.aimedAt ~= nil and now - record.aimedAt <= 0.6,
	}

	if not Combat.sideStep(entry, now, myRoot) then
		table.insert(Combat.active, entry)
	end
end

---Judge one side dash; true when it is finished with. The M1 goes out on the first frame it qualifies.
---@param entry table
---@param now number
---@param myRoot BasePart
---@return boolean
function Combat.sideStep(entry, now, myRoot)
	local record = entry.record
	if not Settings.sideM1 or now - entry.detectedAt > SIDE_ANSWER_WINDOW then
		return true
	end

	-- A real side dash moves them sideways, fast. A person walking or running up to us, or an animation with no
	-- dash behind it, never does, so nothing is answered until the movement shows it.
	if not entry.confirmed then
		-- The newest reading counts: the animation event can arrive before the movement has been looked at.
		local velocity = record.flatVel
		local fresh = record.root.AssemblyLinearVelocity * FLAT
		if not velocity or now - (record.flatVelAt or 0) >= 0.1 or fresh.Magnitude > velocity.Magnitude then
			velocity = fresh
		end

		if entry.right.Magnitude > 0.01 then
			local speed = velocity.Magnitude
			if speed >= SIDE_CONFIRM_SPEED and math.abs(velocity:Dot(entry.right.Unit)) / speed >= SIDE_CONFIRM_SIDEWAYS then
				entry.confirmed = true
			end
		end

		if not entry.confirmed then
			return false
		end
	end

	local r = Combat.read(record, myRoot)

	-- The nearer of where they are and where they will be when the click lands.
	local delay, zone = pickZone(math.min(r.distance, r.landing))
	if not zone then
		return false
	end

	-- Coming at us: they faced us before the dash, face us now, or close in. Inside the close range any
	-- dash counts, since it can only be a dash around us.
	-- With a delay of 0 ms, only a dash that is plainly turned away or running off waits.
	local coming = zone == "close" or entry.aimed or r.dot >= 0.3 or r.closing > 3
	if not coming and delay <= 0 then
		coming = r.dot >= -0.2 and r.closing > -3
	end

	if not coming then
		return false
	end

	-- Knocked down or ragdolled, an M1 cannot go out: the dash is let go instead of clicking into nothing.
	if Block.selfDown() then
		return true
	end

	-- A delay of 0 is the instant M1: the click goes out on the first frame of detection. A set delay is
	-- counted from when the click lands on the server, so the ping is taken off it.
	local wait = delay / 1000
	if wait > 0 then
		wait = math.max(wait - pingLead(), 0)
	end

	if now - entry.detectedAt < wait then
		return false
	end

	-- We already swung, by hand or from an earlier answer: another M1 now would only be a stray one.
	if now - Input.lastM1 < 0.3 or now - Combat.ownSwingAt < 0.25 then
		return true
	end

	if Input.m1Break() then
		Combat.stats.sideM1 = Combat.stats.sideM1 + 1
		log(string.format("%s side dash (%s, %s): M1 after %.0f ms, d=%.1f", record.character.Name, zone, entry.source, (os.clock() - entry.startedAt) * 1000, r.distance))
	end

	return true
end

---Watch every enemy's movement for a side dash the animation did not announce: a sudden sideways burst.
---Judged on a single frame, so the answer is as fast as the position updates arrive.
---@param now number
function Combat.motion(now)
	local myRoot = getMe()
	if not myRoot then
		return
	end

	for _, record in pairs(Combat.enemies) do
		local root = record.root
		if record.alive and root.Parent then
			local distance = ((root.Position - myRoot.Position) * FLAT).Magnitude
			if distance <= 90 then
				-- They face us: remembered, so a dash that turns away still counts as thrown at us.
				local look = root.CFrame.LookVector * FLAT
				local toUs = (myRoot.Position - root.Position) * FLAT
				if look.Magnitude > 0.01 and toUs.Magnitude > 0.01 and look.Unit:Dot(toUs.Unit) >= math.cos(math.rad(60)) then
					record.aimedAt = now
				end

				-- A burst: fast, mostly sideways, and much faster than a moment ago, so a run is not one.
				-- The step since the last frame shows a dash a frame before the replicated velocity does.
				local velocity = root.AssemblyLinearVelocity * FLAT
				local flatPosition = root.Position * FLAT
				if record.lastPos and record.lastPosAt then
					local dt = now - record.lastPosAt
					if dt > 0.004 and dt < 0.05 then
						local step = (flatPosition - record.lastPos) / dt
						if step.Magnitude < 140 and step.Magnitude > velocity.Magnitude then
							velocity = step
						end
					end
				end

				record.lastPos, record.lastPosAt = flatPosition, now
				record.flatVel, record.flatVelAt = velocity, now
				if record.humanoid.FloorMaterial ~= Enum.Material.Air then
					record.groundedAt = now
				end

				local speed = velocity.Magnitude
				local slow = record.slow or 0
				record.slow = slow + (math.min(speed, 40) - slow) * 0.25

				local right = root.CFrame.RightVector * FLAT
				if speed >= SIDE_BURST_SPEED and right.Magnitude > 0.01 and speed - slow >= 14 and not record.burst then
					local sideways = math.abs(velocity:Dot(right.Unit)) / speed

					-- Only a clean dash: on the ground, not hurt (a hit throws people sideways too), not the
					-- knockback after our own swing, and not the front or back dash animation.
					-- A dash thrown mid jump counts too: on the ground a moment ago is enough.
					local grounded = now - (record.groundedAt or 0) < 0.35
					local struck = now - Combat.ownSwingAt < 1.5 and distance <= 15
					local otherDash = now - (record.otherDashAt or 0) < 0.6
					if Settings.sideMovement and sideways >= SIDE_SIDEWAYS and grounded and not struck and not otherDash and not Combat.downed(record, now) and now - (record.hurtAt or 0) > 0.8 then
						record.burst = true
						Combat.startSide(record, now, "movement")
					end
				elseif speed < SIDE_BURST_SPEED * 0.7 then
					record.burst = false
				end
			end
		end
	end
end

-- Enemies.

---An animation of an enemy started.
---@param record table
---@param track AnimationTrack
---@param polled boolean True when the poll found it instead of the event.
function Combat.onTrack(record, track, polled)
	local now = os.clock()
	local last = Combat.seen[track]
	if last and now - last < 0.05 then
		return
	end

	if polled then
		-- A track the game plays again and again is one object: a poll that finds it at its start, long after
		-- the last play, is a new swing whose event was missed. Anything else was already answered.
		if last and not (track.TimePosition < 0.12 and now - last > 0.3) then
			return
		end

		-- A polled track already far into its animation did not just start.
		if track.TimePosition > 0.15 then
			return
		end
	end

	Combat.seen[track] = now
	local id = trackId(track)

	-- Any move of theirs, for telling a back dash cancel from a plain back dash: the cancel follows a move.
	if not track.Looped and ACTION_PRIORITIES[track.Priority] and not (id and DASH_TYPES[id]) then
		record.moveAt = now
	end

	-- A front or back dash is not a side dash: remember it so its speed is not read as one.
	if id and DASH_TYPES[id] and DASH_TYPES[id] ~= "SIDE" then
		record.otherDashAt = now
	end

	local kind = classify(track, id)
	if not kind or Combat.downed(record, now, kind == "SIDE" and SIDE_GRACE or ((kind == "M1" or kind == "UPPER") and 0.35 or nil)) then
		return
	end

	if kind == "SIDE" then
		Combat.startSide(record, now, "animation", track.TimePosition <= SIDE_FRESH, now - track.TimePosition)
		return
	end

	if kind == "BDC" then
		Combat.startBdc(record, now)
		return
	end

	if (kind == "SHOVE" and not Settings.shoveM1) or (kind == "CONSEC" and not Settings.consecBlock) then
		return
	end

	-- Their hurt animation right after our own hit is a reaction, not a swing.
	if (kind == "M1" or kind == "UPPER") and now - (record.hurtAt or 0) < 0.25 and now - Combat.ownSwingAt < 1.2 then
		return
	end

	if (kind == "M1" or kind == "UPPER") and not Settings.autoBlock then
		return
	end

	for _, other in ipairs(Combat.active) do
		if other.record == record and other.kind == kind and now - other.startedAt < 0.08 then
			return
		end
	end

	local myRoot = getMe()
	if not myRoot then
		return
	end

	local entry = {
		kind = kind,
		id = id,
		record = record,
		track = track,
		startedAt = now,
		length = track.Length > 0 and track.Length or 0.5,
		t0 = track.TimePosition,
	}

	if kind == "M1" or kind == "UPPER" then
		Combat.stats.swings = Combat.stats.swings + 1
		local recent = Combat.recent
		recent[#recent + 1] = { at = now, id = id, t0 = entry.t0, entry = entry }
		if #recent > 8 then
			table.remove(recent, 1)
		end
	end

	-- Judged right away, so a swing in range is answered on this very frame.
	if not Combat.stepEntry(entry, now, myRoot) then
		table.insert(Combat.active, entry)
	end
end

---Stop following a character.
---@param character Model
function Combat.remove(character)
	local record = Combat.enemies[character]
	if not record then
		return
	end

	record.alive = false
	for _, connection in ipairs(record.connections) do
		connection:Disconnect()
	end

	Combat.enemies[character] = nil
end

---Follow a character: its animations, its health and its movement.
---@param character Model
function Combat.watch(character)
	if character == localPlayer.Character or Combat.enemies[character] then
		return
	end

	local owner = playersService:GetPlayerFromCharacter(character)
	if owner and Whitelist.ignores(owner) then
		return
	end

	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10)
		local root = character:WaitForChild("HumanoidRootPart", 10)
		local animator = humanoid and (humanoid:FindFirstChildOfClass("Animator") or humanoid:WaitForChild("Animator", 10))
		if not (humanoid and root and animator) or Combat.enemies[character] or not character.Parent then
			return
		end

		local record = {
			character = character,
			humanoid = humanoid,
			root = root,
			animator = animator,
			alive = true,
			connections = {},
		}
		Combat.enemies[character] = record

		table.insert(record.connections, animator.AnimationPlayed:Connect(function(track)
			Combat.onTrack(record, track, false)
		end))
		local lastHealth = humanoid.Health
		table.insert(record.connections, humanoid.HealthChanged:Connect(function(health)
			if health < lastHealth then
				record.hurtAt = os.clock()
			end

			lastHealth = health
		end))
		table.insert(record.connections, character.AncestryChanged:Connect(function()
			if not character.Parent then
				Combat.remove(character)
			end
		end))
		table.insert(record.connections, humanoid.Died:Connect(function()
			Combat.remove(character)
		end))
	end)
end

---Safety net for missed animation events: look at what near enemies are playing.
function Combat.poll()
	local myRoot = getMe()
	if not myRoot then
		return
	end

	local now = os.clock()
	for _, record in pairs(Combat.enemies) do
		if record.alive then
			local distance = (record.root.Position - myRoot.Position).Magnitude

			-- Near enemies are looked at every pass; far ones only a few times a second.
			if distance <= 70 and (distance <= 30 or now - (record.polledAt or 0) >= 0.1) then
				record.polledAt = now
				for _, track in ipairs(record.animator:GetPlayingAnimationTracks()) do
					Combat.onTrack(record, track, true)
				end
			end
		end
	end
end

---Follow every other player, now and as they come, and our own swings and hits.
function Combat.start()
	local function bindPlayer(player)
		if player == localPlayer then
			return
		end

		Whitelist.resolve(player)
		connect(player.CharacterAdded, Combat.watch)
		connect(player.CharacterRemoving, Combat.remove)
		if player.Character then
			Combat.watch(player.Character)
		end
	end

	for _, player in ipairs(playersService:GetPlayers()) do
		bindPlayer(player)
	end

	connect(playersService.PlayerAdded, bindPlayer)

	-- Our own swings, so an answer never doubles up on one already thrown, and our own hits, to learn from.
	local function bindSelf(character)
		-- The last character's connections go now, so nothing piles up across respawns.
		for _, connection in ipairs(Combat.selfConnections) do
			connection:Disconnect()
		end
		table.clear(Combat.selfConnections)
		Combat.selfToken = Combat.selfToken + 1
		local token = Combat.selfToken

		task.spawn(function()
			local humanoid = character:WaitForChild("Humanoid", 10)
			local animator = humanoid and (humanoid:FindFirstChildOfClass("Animator") or humanoid:WaitForChild("Animator", 10))
			if not animator or token ~= Combat.selfToken then
				return
			end

			local lastHealth = humanoid.Health
			table.insert(Combat.selfConnections, humanoid.HealthChanged:Connect(function(health)
				if health < lastHealth - 0.5 then
					Combat.onHurt(os.clock())
				end

				lastHealth = health
			end))

			table.insert(Combat.selfConnections, animator.AnimationPlayed:Connect(function(track)
				local guarding = Block.down or userInputService:IsKeyDown(BLOCK_KEY)
				local id = trackId(track)
				if not track.Looped and not guarding and track.Length > 0.15 and ACTION_PRIORITIES[track.Priority] and not (id and DASH_TYPES[id]) then
					Combat.ownSwingAt = os.clock()
				end
			end))
		end)
	end

	connect(localPlayer.CharacterAdded, bindSelf)
	if localPlayer.Character then
		bindSelf(localPlayer.Character)
	end

	connect(localPlayer.CharacterRemoving, function()
		Block.reset()
		table.clear(Combat.active)
	end)
end

---Everything combat does each frame.
---@param now number
function Combat.step(now)
	if now - Combat.pingAt > 0.5 then
		Combat.pingAt = now
		local ok, value = pcall(function()
			return statsService.Network.ServerStatsItem["Data Ping"]:GetValue()
		end)
		if ok and value then
			Combat.jitter = Combat.jitter * 0.7 + math.abs(value - Combat.ping) * 0.3
			Combat.ping = Combat.ping * 0.7 + value * 0.3
		end
	end

	if now - Combat.pollAt >= (Settings.sideM1 and 0 or 0.025) then
		Combat.pollAt = now
		Combat.poll()
	end

	if Settings.sideM1 then
		Combat.motion(now)
	end

	local myRoot = getMe()
	for index = #Combat.active, 1, -1 do
		local entry = Combat.active[index]
		local finished = true
		if myRoot and entry.record.alive and entry.record.root.Parent then
			finished = Combat.stepEntry(entry, now, myRoot)
		end

		if finished then
			if entry.blockEnd then
				Block.cut(entry.blockEnd)
			end

			table.remove(Combat.active, index)
		end
	end

	Block.update()
end

-- Movement.

local Movement = {}

---The length multiplier set for a kind of dash.
---@param kind string
---@return number
function Movement.lengthFor(kind)
	if kind == "BACK" then
		return Settings.backDashLength
	end

	if kind == "FRONT" then
		return Settings.frontDashLength
	end

	return Settings.sideDashLength
end

---One of our own dashes just started: remember it, so the loop can stretch it.
---@param kind string
function Movement.boost(kind)
	if Movement.lengthFor(kind) > 1.001 then
		Movement.dash = { kind = kind, startedAt = os.clock(), peak = 0 }
	end
end

---Stretch the running dash. Each frame the character is moved on by the extra share of what the dash
---covers, so a length of 1.5 goes half again as far. Velocity is never touched, so the dash ends the way the
---game ends it and the stretch never compounds.
---@param dt number
function Movement.update(dt)
	local dash = Movement.dash
	if not dash then
		return
	end

	local factor = Movement.lengthFor(dash.kind)
	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local now = os.clock()
	if factor <= 1.001 or not root or not humanoid or humanoid.Health <= 0 or now - dash.startedAt > 1.2 then
		Movement.dash = nil
		return
	end

	local velocity = root.AssemblyLinearVelocity * FLAT
	local speed = velocity.Magnitude
	dash.peak = math.max(dash.peak, speed)

	-- Over once the dash has slowed back to walking pace after its burst.
	if dash.peak >= 30 and speed < 24 then
		Movement.dash = nil
		return
	end

	if speed < 24 then
		return
	end

	local extra = velocity * (factor - 1) * math.min(dt, 0.05)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }

	-- A wall ahead stops the push, so the stretch never carries us through it.
	if workspace:Raycast(root.Position, extra + extra.Unit * 2, params) then
		return
	end

	root.CFrame = root.CFrame + extra
end

---Follow our own animator, again after every respawn, to stretch our dashes.
function Movement.bind()
	local function bindCharacter(character)
		task.spawn(function()
			local humanoid = character:WaitForChild("Humanoid", 10)
			local animator = humanoid and (humanoid:FindFirstChildOfClass("Animator") or humanoid:WaitForChild("Animator", 10))
			if not animator then
				return
			end

			connect(animator.AnimationPlayed, function(track)
				if track.Looped then
					return
				end

				local dashKind = DASH_TYPES[trackId(track) or ""]
				if dashKind then
					Movement.boost(dashKind)
				end
			end)
		end)
	end

	connect(localPlayer.CharacterAdded, bindCharacter)
	if localPlayer.Character then
		bindCharacter(localPlayer.Character)
	end
end

-- Gui.

local TOGGLE_KEYS = {
	{ setting = "autoBlock", key = "keyAutoBlock", title = "Auto Block" },
	{ setting = "sideM1", key = "keySideM1", title = "Side Dash M1" },
	{ setting = "bdcM1", key = "keyBdcM1", title = "BDC M1" },
	{ setting = "shoveM1", key = "keyShoveM1", title = "Shove M1" },
	{ setting = "consecBlock", key = "keyConsecBlock", title = "Consecutive Block" },
}

---Create an instance, set its properties and parent it.
---@param class string
---@param properties table
---@param parent Instance?
---@return Instance
local function create(class, properties, parent)
	local instance = Instance.new(class)
	for key, value in pairs(properties) do
		instance[key] = value
	end

	instance.Parent = parent
	return instance
end

---Round the corners of a gui object.
---@param parent GuiObject
---@param radius number
local function corner(parent, radius)
	return create("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

---Draw an outline around a gui object.
---@param parent GuiObject
---@param color Color3
---@param thickness number
---@param transparency number
local function outline(parent, color, thickness, transparency)
	return create("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

---A text label with the menu's look.
---@param parent Instance
---@param properties table
---@return TextLabel
local function label(parent, properties)
	local settings = {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextColor3 = COLORS.text,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for key, value in pairs(properties) do
		settings[key] = value
	end

	return create("TextLabel", settings, parent)
end

---Whether an input is a click or a tap.
---@param input InputObject
---@return boolean
local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

---Next layout order inside a container.
---@param parent Instance
---@return number
function Gui.nextOrder(parent)
	local order = (Gui.orders[parent] or 0) + 1
	Gui.orders[parent] = order
	return order
end

---Register a function that redraws a control; a setting can be shown by several controls.
---@param key string
---@param refresh function
function Gui.bindRefresh(key, refresh)
	Gui.refreshers[key] = Gui.refreshers[key] or {}
	table.insert(Gui.refreshers[key], refresh)
end

---Change a setting, save it and refresh the control that shows it.
---@param key string
---@param value any
function Gui.set(key, value)
	Settings[key] = value
	Config.queue()
	for _, refresh in ipairs(Gui.refreshers[key] or {}) do
		refresh()
	end
	Gui.updateGates()
end

---A short message at the bottom of the screen.
---@param text string
function Gui.notify(text)
	if not Gui.gui then
		return
	end

	local toast = create("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -24),
		Size = UDim2.fromOffset(0, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Text = text,
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		ZIndex = 50,
	}, Gui.gui)
	corner(toast, 8)
	outline(toast, COLORS.accent, 1, 0.4)
	create("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, toast)

	task.delay(1.6, function()
		if not toast.Parent then
			return
		end

		tweenService:Create(toast, TweenInfo.new(0.25), { BackgroundTransparency = 1, TextTransparency = 1 }):Play()
		task.wait(0.3)
		toast:Destroy()
	end)
end

---Follow the pointer until it is released: the callback gets its position on every move.
---@param input InputObject
---@param callback function
function Gui.beginDrag(input, callback)
	Gui.drag = { input = input, callback = callback }
	callback(input.Position)
end

-- A card of rows, in one of the two columns of a page. Its title sits inside, at the top.

---@param page table
---@param title string
---@param column number 1 or 2
---@return Frame
function Gui.panel(page, title, column)
	local parent = page.columns[column]
	local body = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		LayoutOrder = Gui.nextOrder(parent),
	}, parent)
	corner(body, 10)
	outline(body, COLORS.line, 1, 0)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, body)
	create("UIPadding", { PaddingBottom = UDim.new(0, 8) }, body)

	local header = create("Frame", {
		Size = UDim2.new(1, 0, 0, 36),
		BackgroundTransparency = 1,
		LayoutOrder = Gui.nextOrder(body),
	}, body)
	label(header, {
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.new(1, -32, 1, 0),
		Text = title,
		TextColor3 = COLORS.dim,
		TextSize = 13,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	return body
end

---A row with a title and a small line under it. The text is scaled to fit between its edges: `left` is the
---space before it and `right` the space kept for the control on the right.
---@param body Frame
---@param title string
---@param subtitle string?
---@param left number?
---@param right number?
---@return Frame
function Gui.row(body, title, subtitle, left, right)
	left = left or 16
	right = right or 14
	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, subtitle and 46 or 38),
		BackgroundTransparency = 1,
		LayoutOrder = Gui.nextOrder(body),
	}, body)

	local name = label(row, {
		Position = UDim2.fromOffset(left, subtitle and 6 or 0),
		Size = UDim2.new(1, -(left + right), 0, subtitle and 20 or 38),
		Text = title,
		TextSize = 13,
		TextScaled = true,
	})
	create("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 8 }, name)

	if subtitle then
		local small = label(row, {
			Position = UDim2.fromOffset(left, 26),
			Size = UDim2.new(1, -(left + right), 0, 14),
			Text = subtitle,
			TextColor3 = COLORS.dim,
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextScaled = true,
		})
		create("UITextSizeConstraint", { MaxTextSize = 11, MinTextSize = 7 }, small)
	end

	return row
end

---A checkbox bound to a setting. The whole row can be pressed.
---@param body Frame
---@param title string
---@param subtitle string?
---@param key string
function Gui.toggle(body, title, subtitle, key)
	local row = Gui.row(body, title, subtitle, 46, 14)
	local box = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = COLORS.field,
		BorderSizePixel = 0,
	}, row)
	corner(box, 5)
	local edge = outline(box, COLORS.line, 1, 0)

	-- The tick is two short bars: a small one and a long one.
	local tick = {}
	for index, spec in ipairs({
		{ Vector2.new(6, 11), Vector2.new(2, 6), -45 },
		{ Vector2.new(10.5, 9), Vector2.new(2, 11), 45 },
	}) do
		tick[index] = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(spec[1].X, spec[1].Y),
			Size = UDim2.fromOffset(spec[2].X, spec[2].Y),
			Rotation = spec[3],
			BackgroundColor3 = COLORS.accent,
			BorderSizePixel = 0,
			Visible = false,
		}, box)
	end

	local hit = create("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false }, row)

	local function refresh()
		local on = Settings[key] == true
		edge.Color = on and COLORS.accent or COLORS.line
		for _, bar in ipairs(tick) do
			bar.Visible = on
		end
	end

	Gui.bindRefresh(key, refresh)
	refresh()
	connect(hit.MouseButton1Click, function()
		Gui.set(key, not Settings[key])
	end)
end

---A button that captures the next key pressed. Backspace clears it, Escape cancels.
---@param body Frame
---@param title string
---@param subtitle string?
---@param key string
function Gui.keybind(body, title, subtitle, key)
	local row = Gui.row(body, title, subtitle, 16, 104)
	local button = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(78, 26),
		BackgroundColor3 = COLORS.field,
		Text = "",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		AutoButtonColor = false,
	}, row)
	corner(button, 6)
	outline(button, COLORS.line, 1, 0)

	local function refresh()
		local value = tostring(Settings[key])
		button.Text = value
		button.TextColor3 = value == "None" and COLORS.dim or COLORS.text
	end

	Gui.bindRefresh(key, refresh)
	refresh()
	connect(button.MouseButton1Click, function()
		button.Text = "press a key"
		button.TextColor3 = COLORS.accent
		Gui.capture = function(code)
			Gui.capture = nil
			if code == Enum.KeyCode.Escape then
				refresh()
				return
			end

			if code == Enum.KeyCode.Backspace then
				Gui.set(key, "None")
				return
			end

			if key ~= "keyMenu" and code.Name == Settings.keyMenu then
				Gui.notify(code.Name .. " opens the menu")
				refresh()
				return
			end

			-- A key drives one feature; the older bind lets it go.
			for _, bind in ipairs(TOGGLE_KEYS) do
				if bind.key ~= key and Settings[bind.key] == code.Name then
					Gui.set(bind.key, "None")
				end
			end

			Gui.set(key, code.Name)
		end
	end)
end

---A slider bound to a number setting; the value beside it follows the drag at once.
---@param body Frame
---@param title string
---@param subtitle string?
---@param key string
---@param minimum number
---@param maximum number
---@param step number
---@param format function Turns the value into the text shown.
function Gui.slider(body, title, subtitle, key, minimum, maximum, step, format)
	local row = Gui.row(body, title, subtitle, 16, 150)
	local control = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(130, 26),
		BackgroundTransparency = 1,
	}, row)
	local valueLabel = label(control, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(52, 16),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLORS.dim,
		TextScaled = true,
	})
	create("UITextSizeConstraint", { MaxTextSize = 12, MinTextSize = 8 }, valueLabel)
	local hit = create("TextButton", {
		Size = UDim2.fromOffset(74, 26),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
	}, control)
	local track = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, -8, 0, 4),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 2)
	local fill = create("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = COLORS.accent, BorderSizePixel = 0 }, track)
	corner(fill, 2)
	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 6)

	local function refresh()
		local alpha = math.clamp((Settings[key] - minimum) / (maximum - minimum), 0, 1)
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.fromScale(alpha, 0.5)
		valueLabel.Text = format(Settings[key])
	end

	local function setFromPosition(position)
		local alpha = math.clamp((position.X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		local value = minimum + math.floor((maximum - minimum) * alpha / step + 0.5) * step
		Gui.set(key, math.clamp(math.floor(value * 1000 + 0.5) / 1000, minimum, maximum))
	end

	Gui.bindRefresh(key, refresh)
	refresh()
	connect(hit.InputBegan, function(input)
		if isPointer(input) then
			Gui.beginDrag(input, setFromPosition)
		end
	end)
end

---A small heading in the sidebar that starts a group of tabs.
---@param text string
function Gui.sidebarHeader(text)
	local header = label(Gui.sidebar, {
		Size = UDim2.new(1, 0, 0, 28),
		Text = text,
		TextColor3 = COLORS.dim,
		Font = Enum.Font.Gotham,
		TextSize = 11,
		LayoutOrder = Gui.nextOrder(Gui.sidebar),
	})
	create("UIPadding", { PaddingLeft = UDim.new(0, 14) }, header)
end

---Add a tab with a page of two columns.
---@param name string
---@return table
function Gui.addTab(name)
	local frame = create("ScrollingFrame", {
		Position = UDim2.fromOffset(Gui.contentX, 46),
		Size = UDim2.new(1, -(Gui.contentX + 12), 1, -56),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = COLORS.accentDark,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, Gui.window)
	create("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, frame)

	local stack = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, frame)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, stack)
	local grid = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, stack)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 12),
	}, grid)

	local columns = {}
	for index = 1, 2 do
		columns[index] = create("Frame", {
			Size = UDim2.new(0.5, -6, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			LayoutOrder = index,
		}, grid)
		create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 16) }, columns[index])
	end

	local button = create("TextButton", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		LayoutOrder = Gui.nextOrder(Gui.sidebar),
	}, Gui.sidebar)
	corner(button, 7)
	local bar = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(3, 0),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
	}, button)
	corner(bar, 2)
	local text = label(button, {
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -14, 1, 0),
		Text = name,
		TextColor3 = COLORS.dim,
		TextSize = 13,
	})

	local page = { name = name, frame = frame, stack = stack, columns = columns, button = button, bar = bar, text = text }
	Gui.pages[name] = page
	connect(button.MouseButton1Click, function()
		Gui.select(name)
	end)

	return page
end

---Show one page and mark its tab.
---@param name string
function Gui.select(name)
	if not Gui.pages[name] then
		return
	end

	Settings.lastTab = name
	Config.queue()
	for pageName, page in pairs(Gui.pages) do
		local selected = pageName == name
		page.frame.Visible = selected
		Gui.title.Text = selected and pageName or Gui.title.Text
		page.text.TextColor3 = selected and COLORS.text or COLORS.dim
		tweenService:Create(page.button, TweenInfo.new(0.12), { BackgroundTransparency = selected and 0.1 or 1 }):Play()
		tweenService:Create(page.bar, TweenInfo.new(0.12), { Size = UDim2.fromOffset(3, selected and 18 or 0) }):Play()
	end
end

---Open or close the window.
---@param open boolean
function Gui.setOpen(open)
	Gui.open = open
	Gui.token = (Gui.token or 0) + 1
	local token = Gui.token
	if open then
		Gui.window.Visible = true
		Gui.scale.Scale = 0.94
		tweenService:Create(Gui.scale, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		return
	end

	tweenService:Create(Gui.scale, TweenInfo.new(0.12), { Scale = 0.94 }):Play()
	task.delay(0.12, function()
		if Gui.token == token then
			Gui.window.Visible = false
		end
	end)
end

-- Art: the picture behind the window, written next to the config the first time it is needed.
local ART = {
	bg = table.concat({
		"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",
		"EAM/EP8Alrz/ALn/AP/Z",
	}, ""),
}

---Write a picture to disk and return the asset to show it, or nil when the executor cannot.
---@param name string
---@param data string Base64 of the file.
---@param extension string? png unless given.
---@return string?
local function artAsset(name, data, extension)
	local decode = (crypt and crypt.base64decode) or base64decode
	if not (writefile and getcustomasset and decode) then
		return nil
	end

	pcall(makefolder, CONFIG_FOLDER)
	local path = CONFIG_FOLDER .. "/art_" .. name .. "_5." .. (extension or "png")
	local ok = pcall(function()
		if not (isfile and isfile(path)) then
			writefile(path, decode(data))
		end
	end)
	if not ok then
		return nil
	end

	local found, asset = pcall(getcustomasset, path)
	return found and asset or nil
end

---A picture of the user's own in the folder becomes the backdrop: wjjck/background.png or .jpg.
---@return string?
local function backgroundAsset()
	if not (isfile and getcustomasset) then
		return nil
	end

	for _, extension in ipairs({ "png", "jpg", "jpeg" }) do
		local path = CONFIG_FOLDER .. "/background." .. extension
		if isfile(path) then
			local ok, asset = pcall(getcustomasset, path)
			if ok then
				return asset
			end
		end
	end

	return artAsset("bg", ART.bg, "jpg")
end

---A small heading above a group of rows inside a panel, and the frame the group's rows go into. When a
---check is given, the rows are dimmed and locked while it fails.
---@param body Frame
---@param title string
---@param check function?
---@return Frame
function Gui.section(body, title, check)
	if title ~= "" then
		label(body, {
			Size = UDim2.new(1, -32, 0, 26),
			Position = UDim2.fromOffset(16, 0),
			Text = string.upper(title),
			TextColor3 = COLORS.dim,
			Font = Enum.Font.GothamBold,
			TextSize = 10,
			LayoutOrder = Gui.nextOrder(body),
		})
	end

	local wrapper = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = Gui.nextOrder(body),
	}, body)
	local inner = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, wrapper)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, inner)

	if check then
		local cover = create("TextButton", {
			Size = UDim2.fromOffset(0, 0),
			BackgroundColor3 = COLORS.panel,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			Text = "",
			AutoButtonColor = false,
			Visible = false,
			ZIndex = 10,
		}, wrapper)
		table.insert(Gui.gates, { cover = cover, inner = inner, check = check })
	end

	return inner
end

---Dim and lock every group whose requirement is not met.
function Gui.updateGates()
	for _, gate in ipairs(Gui.gates) do
		local locked = not gate.check()
		gate.cover.Visible = locked
		if locked then
			gate.cover.Size = UDim2.fromOffset(gate.inner.AbsoluteSize.X, gate.inner.AbsoluteSize.Y)
		end
	end
end

---A row with a live value on the right, read through a function.
---@param body Frame
---@param title string
---@param read function
function Gui.stat(body, title, read)
	local row = Gui.row(body, title, nil, 16, 110)
	local value = label(row, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(90, 20),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
	})
	table.insert(Gui.stats, { label = value, read = read })
end

---Build the window, its tabs and the button that opens it.
function Gui.build()
	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local width = math.clamp(viewport.X - 40, 480, 820)
	local height = math.clamp(viewport.Y - 110, 320, 500)
	local sideWidth = 176

	Gui.gui = create("ScreenGui", {
		Name = "Wjjck",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 100,
	})
	Gui.gui.Parent = (gethui and gethui()) or coreGui

	Gui.window = create("Frame", {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 26),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
	}, Gui.gui)
	corner(Gui.window, 12)
	outline(Gui.window, COLORS.line, 1, 0)
	Gui.scale = create("UIScale", {}, Gui.window)
	Gui.open = true

	-- The picture sits behind the pages. It is darkened and fades in from the sidebar, so the cards stay readable.
	local asset = backgroundAsset()
	if asset then
		local picture = create("ImageLabel", {
			Position = UDim2.fromOffset(sideWidth, 0),
			Size = UDim2.new(1, -sideWidth, 1, 0),
			BackgroundTransparency = 1,
			Image = asset,
			ImageColor3 = Color3.fromRGB(150, 150, 160),
			ImageTransparency = 0.3,
			ScaleType = Enum.ScaleType.Crop,
			ZIndex = 0,
		}, Gui.window)
		create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.3, 0.45),
				NumberSequenceKeypoint.new(1, 0),
			}),
		}, picture)
		create("Frame", {
			Position = UDim2.fromOffset(sideWidth, 0),
			Size = UDim2.new(1, -sideWidth, 1, 0),
			BackgroundColor3 = COLORS.bg,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, Gui.window)
	end

	-- The sidebar is solid and a shade darker than the pages.
	create("Frame", {
		Size = UDim2.new(0, sideWidth, 1, 0),
		BackgroundColor3 = COLORS.side,
		BorderSizePixel = 0,
	}, Gui.window)
	create("Frame", {
		Position = UDim2.fromOffset(sideWidth, 0),
		Size = UDim2.new(0, 1, 1, 0),
		BackgroundColor3 = COLORS.line,
		BorderSizePixel = 0,
	}, Gui.window)

	-- The name and a small line under it.
	local brand = label(Gui.window, {
		Position = UDim2.fromOffset(20, 16),
		Size = UDim2.fromOffset(sideWidth - 30, 28),
		Text = 'Wjjck<font color="#BE7890">.</font>',
		RichText = true,
		Font = Enum.Font.GothamMedium,
		TextSize = 24,
		TextScaled = true,
	})
	create("UITextSizeConstraint", { MaxTextSize = 24, MinTextSize = 12 }, brand)
	label(Gui.window, {
		Position = UDim2.fromOffset(21, 46),
		Size = UDim2.fromOffset(sideWidth - 30, 12),
		Text = "STAY AHEAD",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.Gotham,
		TextSize = 9,
	})

	-- The top strip drags the window; the close button sits at its right.
	local titleBar = create("Frame", {
		Position = UDim2.fromOffset(sideWidth + 1, 0),
		Size = UDim2.new(1, -(sideWidth + 1), 0, 40),
		BackgroundTransparency = 1,
		Active = true,
	}, Gui.window)
	local closeButton = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.fromOffset(26, 26),
		BackgroundColor3 = COLORS.field,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Text = "x",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		AutoButtonColor = false,
	}, titleBar)
	corner(closeButton, 13)
	connect(closeButton.MouseButton1Click, function()
		Gui.setOpen(false)
	end)

	connect(titleBar.InputBegan, function(input)
		if isPointer(input) then
			local start = input.Position
			local origin = Gui.window.Position
			Gui.beginDrag(input, function(position)
				local moved = position - start
				Gui.window.Position = UDim2.new(origin.X.Scale, origin.X.Offset + moved.X, origin.Y.Scale, origin.Y.Offset + moved.Y)
			end)
		end
	end)

	-- The tabs, in two groups.
	Gui.sidebar = create("Frame", {
		Position = UDim2.fromOffset(8, 74),
		Size = UDim2.new(0, sideWidth - 16, 1, -140),
		BackgroundTransparency = 1,
	}, Gui.window)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, Gui.sidebar)
	Gui.contentX = sideWidth + 14

	-- The status card at the bottom of the sidebar.
	local card = create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 8, 1, -12),
		Size = UDim2.new(0, sideWidth - 16, 0, 46),
		BackgroundColor3 = COLORS.panel,
		BorderSizePixel = 0,
	}, Gui.window)
	corner(card, 9)
	outline(card, COLORS.line, 1, 0)
	Gui.dot = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
	}, card)
	corner(Gui.dot, 4)
	Gui.status = label(card, {
		Position = UDim2.fromOffset(28, 7),
		Size = UDim2.new(1, -36, 0, 16),
		Text = "Idle",
		TextSize = 12,
		TextScaled = true,
	})
	create("UITextSizeConstraint", { MaxTextSize = 12, MinTextSize = 8 }, Gui.status)
	Gui.statusSub = label(card, {
		Position = UDim2.fromOffset(28, 24),
		Size = UDim2.new(1, -36, 0, 14),
		Text = "no modules on",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextScaled = true,
	})
	create("UITextSizeConstraint", { MaxTextSize = 10, MinTextSize = 7 }, Gui.statusSub)

	-- Pages report their name here; it is not shown, the sidebar already says where you are.
	Gui.title = create("TextLabel", { Visible = false, Text = "" }, Gui.window)

	Gui.sidebarHeader("Features")

	-- Home.
	local home = Gui.addTab("Home")
	local quick = Gui.panel(home, "Combat", 1)
	Gui.toggle(quick, "Auto Block", nil, "autoBlock")
	Gui.toggle(quick, "Side Dash M1", nil, "sideM1")
	Gui.toggle(quick, "BDC M1", nil, "bdcM1")
	Gui.toggle(quick, "Shove M1", nil, "shoveM1")
	Gui.toggle(quick, "Consecutive Block", nil, "consecBlock")

	local session = Gui.panel(home, "This session", 2)
	Gui.stat(session, "Swings seen", function()
		return tostring(Combat.stats.swings)
	end)
	Gui.stat(session, "Blocked", function()
		return tostring(Combat.stats.blocked)
	end)
	Gui.stat(session, "Side dash M1s", function()
		return tostring(Combat.stats.sideM1)
	end)
	Gui.stat(session, "BDC M1s", function()
		return tostring(Combat.stats.bdc)
	end)
	Gui.stat(session, "Shove M1s", function()
		return tostring(Combat.stats.shove)
	end)
	Gui.stat(session, "Consec blocks", function()
		return tostring(Combat.stats.consec)
	end)

	-- Combat.
	local combat = Gui.addTab("Combat")

	local block = Gui.panel(combat, "Auto Block", 1)
	Gui.toggle(block, "Enabled", "Blocks M1s and uppercuts", "autoBlock")
	Gui.keybind(block, "Toggle Key", "Backspace clears it", "keyAutoBlock")
	Gui.slider(block, "Block Range", "How close an M1 has to be", "blockRange", 4, 20, 1, function(value)
		return string.format("%d studs", value)
	end)
	Gui.slider(block, "Aim Cone", "How directly they must face you", "blockAim", 20, 90, 5, function(value)
		return string.format("%d°", value)
	end)

	local shove = Gui.panel(combat, "Shove M1", 1)
	Gui.toggle(shove, "Enabled", "M1 the moment a shove is thrown at you", "shoveM1")
	Gui.keybind(shove, "Toggle Key", "Backspace clears it", "keyShoveM1")
	Gui.slider(shove, "M1 Delay", "Wait before the M1", "shoveDelay", 50, 500, 10, function(value)
		return string.format("%dms", value)
	end)

	local consec = Gui.panel(combat, "Consecutive Block", 1)
	Gui.toggle(consec, "Enabled", "Blocks a consecutive string, lets go before the last hit", "consecBlock")
	Gui.keybind(consec, "Toggle Key", "Backspace clears it", "keyConsecBlock")
	Gui.slider(consec, "Block Chance", "How often it reacts", "consecChance", 0, 100, 5, function(value)
		return string.format("%d%%", value)
	end)

	-- Side dash M1, close mode and far mode are one module: the modes only work while it is on.
	local side = Gui.panel(combat, "Side Dash M1", 2)
	Gui.toggle(side, "Enabled", "M1 on a side dash", "sideM1")
	Gui.keybind(side, "Toggle Key", "Backspace clears it", "keySideM1")
	Gui.toggle(side, "Detect by movement", "Also reads sudden sideways bursts. Off: only the dash animation counts", "sideMovement")

	local function sideOn()
		return Settings.sideM1 == true
	end

	local closeGroup = Gui.section(side, "Close mode", sideOn)
	Gui.toggle(closeGroup, "Enabled", "Catches dashes right next to you", "closeMode")
	local closeControls = Gui.section(side, "", function()
		return Settings.sideM1 and Settings.closeMode
	end)
	Gui.slider(closeControls, "Range", "Studs", "closeRange", 3, 30, 1, function(value)
		return string.format("%d", value)
	end)
	Gui.slider(closeControls, "Delay", "0ms is instant", "closeDelay", 0, 300, 5, function(value)
		return string.format("%dms", value)
	end)

	local farGroup = Gui.section(side, "Far mode", sideOn)
	Gui.toggle(farGroup, "Enabled", "Catches dashes coming from range", "farMode")
	local farControls = Gui.section(side, "", function()
		return Settings.sideM1 and Settings.farMode
	end)
	Gui.slider(farControls, "Range", "Studs", "farRange", 10, 80, 1, function(value)
		return string.format("%d", value)
	end)
	Gui.slider(farControls, "Delay", "0ms is instant", "farDelay", 0, 300, 5, function(value)
		return string.format("%dms", value)
	end)

	-- BDC M1: fixed range and no delay, so nothing to tune.
	local bdc = Gui.panel(combat, "BDC M1", 2)
	Gui.toggle(bdc, "Enabled", "M1 someone who back dash cancels a move", "bdcM1")
	Gui.keybind(bdc, "Toggle Key", "Backspace clears it", "keyBdcM1")
	Gui.stat(bdc, "Range", function()
		return string.format("%d studs", BDC_RANGE)
	end)
	Gui.stat(bdc, "M1 delay", function()
		return "0 ms"
	end)

	-- Movement.
	local movement = Gui.addTab("Movement")
	local lengths = Gui.panel(movement, "Dash Length", 1)
	local function times(value)
		return string.format("%.2fx", value)
	end
	Gui.slider(lengths, "Side Dash", "Carries you further, 1.00x is normal", "sideDashLength", 1, 2, 0.01, times)
	Gui.slider(lengths, "Front Dash", "Carries you further, 1.00x is normal", "frontDashLength", 1, 2, 0.01, times)
	Gui.slider(lengths, "Back Dash", "Carries you further, 1.00x is normal", "backDashLength", 1, 2, 0.01, times)

	-- Whitelist.
	local whitelist = Gui.addTab("Whitelist")
	local rules = Gui.panel(whitelist, "Whitelist", 1)
	Gui.toggle(rules, "Enabled", "Listed players are ignored by every module", "whitelistOn")
	Gui.toggle(rules, "Ignore friends", "Your Roblox friends are ignored too", "whitelistFriends")
	Gui.bindRefresh("whitelistOn", Whitelist.apply)
	Gui.bindRefresh("whitelistFriends", Whitelist.apply)

	local adder = Gui.panel(whitelist, "Add player", 1)
	local addRow = Gui.row(adder, "Username", nil)
	for _, child in ipairs(addRow:GetChildren()) do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local box = create("TextBox", {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -104, 1, -12),
		BackgroundColor3 = COLORS.off,
		BorderSizePixel = 0,
		Text = "",
		PlaceholderText = "username or display name",
		PlaceholderColor3 = COLORS.dim,
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		ClearTextOnFocus = false,
	}, addRow)
	corner(box, 6)
	create("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
	local addButton = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(70, 26),
		BackgroundColor3 = COLORS.accent,
		Text = "Add",
		TextColor3 = COLORS.ink,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		AutoButtonColor = false,
	}, addRow)
	corner(addButton, 6)
	local function submit()
		Whitelist.addName(box.Text)
		box.Text = ""
	end
	connect(addButton.MouseButton1Click, submit)
	connect(box.FocusLost, function(enterPressed)
		if enterPressed then
			submit()
		end
	end)

	local listedPanel = Gui.panel(whitelist, "Whitelisted", 2)
	Whitelist.listed = Whitelist.slots(listedPanel, 10)
	local serverPanel = Gui.panel(whitelist, "In this server", 2)
	Whitelist.server = Whitelist.slots(serverPanel, 16)
	Whitelist.signature = ""
	Whitelist.redraw()

	-- Settings.
	Gui.sidebarHeader("Utility")
	local settings = Gui.addTab("Settings")
	local menu = Gui.panel(settings, "Menu", 1)
	Gui.keybind(menu, "Menu Key", "Opens and closes the window", "keyMenu")

	Gui.select(Gui.pages[Settings.lastTab] and Settings.lastTab or "Home")
	Gui.updateGates()

	-- Round button that opens the window, for touch.
	Gui.launcher = create("TextButton", {
		Position = UDim2.fromOffset(12, 70),
		Size = UDim2.fromOffset(40, 40),
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.1,
		Text = "W",
		TextColor3 = COLORS.accent,
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		AutoButtonColor = false,
	}, Gui.gui)
	corner(Gui.launcher, 20)
	outline(Gui.launcher, COLORS.accent, 1.5, 0.2)
	connect(Gui.launcher.MouseButton1Click, function()
		Gui.setOpen(not Gui.open)
	end)

	-- Keys, drags and the menu key.
	connect(userInputService.InputBegan, function(input, processed)
		if Gui.capture and input.UserInputType == Enum.UserInputType.Keyboard then
			Gui.capture(input.KeyCode)
			return
		end

		if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end

		local name = input.KeyCode.Name
		if name == Settings.keyMenu then
			Gui.setOpen(not Gui.open)
			return
		end

		for _, bind in ipairs(TOGGLE_KEYS) do
			if Settings[bind.key] == name then
				Gui.set(bind.setting, not Settings[bind.setting])
				Gui.notify(bind.title .. (Settings[bind.setting] and " enabled" or " disabled"))
			end
		end
	end)
	connect(userInputService.InputChanged, function(input)
		local drag = Gui.drag
		if not drag then
			return
		end

		if drag.input.UserInputType == Enum.UserInputType.Touch then
			if input == drag.input then
				drag.callback(input.Position)
			end
		elseif input.UserInputType == Enum.UserInputType.MouseMovement then
			drag.callback(input.Position)
		end
	end)
	connect(userInputService.InputEnded, function(input)
		local drag = Gui.drag
		if drag and (input == drag.input or (isPointer(input) and input.UserInputType == drag.input.UserInputType)) then
			Gui.drag = nil
		end
	end)
end

---Keep the status card and the live values up to date.
---@param now number
function Gui.tick(now)
	if not Gui.window then
		return
	end

	if now - (Gui.tickAt or 0) < 0.25 then
		return
	end

	Gui.tickAt = now
	Whitelist.redraw()
	local armed = Settings.autoBlock or Settings.sideM1 or Settings.bdcM1 or Settings.shoveM1 or Settings.consecBlock
	local on = 0
	for _, bind in ipairs(TOGGLE_KEYS) do
		if Settings[bind.setting] then
			on += 1
		end
	end

	Gui.status.Text = armed and "Armed" or "Idle"
	Gui.statusSub.Text = on == 0 and "no modules on" or (on .. (on == 1 and " module on" or " modules on"))
	Gui.dot.BackgroundColor3 = armed and COLORS.accent or COLORS.off
	for _, item in ipairs(Gui.stats) do
		item.label.Text = item.read()
	end

	Gui.updateGates()
end

-- Whitelist: players every module leaves alone, picked by name or by being a Roblox friend.

---Whether the modules should ignore this player.
---@param player Player
---@return boolean
function Whitelist.ignores(player)
	if not Settings.whitelistOn or player == localPlayer then
		return false
	end

	if Settings.whitelist[tostring(player.UserId)] then
		return true
	end

	return Settings.whitelistFriends and Whitelist.friends[player.UserId] == true
end

---Stop following whitelisted players and follow everyone else.
function Whitelist.apply()
	for _, player in ipairs(playersService:GetPlayers()) do
		local character = player ~= localPlayer and player.Character
		if character then
			if Whitelist.ignores(player) then
				Combat.remove(character)
			else
				Combat.watch(character)
			end
		end
	end

	Whitelist.refresh()
end

---Ask Roblox whether a player is our friend. The answer is kept and the lists are redrawn when it arrives.
---@param player Player
function Whitelist.resolve(player)
	local id = player.UserId
	if player == localPlayer or Whitelist.friends[id] ~= nil or Whitelist.pending[id] then
		return
	end

	Whitelist.pending[id] = true
	task.spawn(function()
		local ok, result = pcall(localPlayer.IsFriendsWith, localPlayer, id)
		Whitelist.pending[id] = nil
		if not ok then
			log("friend check failed for " .. player.Name)
			return
		end

		Whitelist.friends[id] = result == true
		if result then
			Whitelist.apply()
		else
			Whitelist.refresh()
		end
	end)
end

---Check everyone in the server.
function Whitelist.resolveAll()
	for _, player in ipairs(playersService:GetPlayers()) do
		Whitelist.resolve(player)
	end
end

---Put a player on the list.
---@param userId number
---@param name string
function Whitelist.add(userId, name)
	if userId == localPlayer.UserId then
		Gui.notify("That is you")
		return
	end

	Settings.whitelist[tostring(userId)] = name
	Config.queue()
	Gui.notify(name .. " whitelisted")
	Whitelist.apply()
end

---Take a player off the list.
---@param userId number
function Whitelist.remove(userId)
	local name = Settings.whitelist[tostring(userId)]
	if not name then
		return
	end

	Settings.whitelist[tostring(userId)] = nil
	Config.queue()
	Gui.notify(name .. " removed")
	Whitelist.apply()
end

---Add the name typed in the box: a player here by name or display name, otherwise anyone on Roblox.
---@param text string
function Whitelist.addName(text)
	text = string.match(text or "", "^%s*(.-)%s*$")
	if text == "" then
		Gui.notify("Type a username first")
		return
	end

	local lowered = string.lower(text)
	for _, player in ipairs(playersService:GetPlayers()) do
		if string.lower(player.Name) == lowered or string.lower(player.DisplayName) == lowered then
			Whitelist.add(player.UserId, player.Name)
			return
		end
	end

	task.spawn(function()
		local ok, id = pcall(playersService.GetUserIdFromNameAsync, playersService, text)
		if ok and type(id) == "number" then
			Whitelist.add(id, text)
		else
			Gui.notify("No Roblox user called " .. text)
		end
	end)
end

---Rows with a name, a note and one button, filled in place so nothing is rebuilt.
---@param body Frame
---@param count number
---@return table slots
function Whitelist.slots(body, count)
	local slots = {}
	for index = 1, count do
		local row = Gui.row(body, "", "")
		for _, child in ipairs(row:GetChildren()) do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end

		row.Visible = false
		local slot = { row = row }
		slot.title = label(row, {
			Position = UDim2.fromOffset(12, 7),
			Size = UDim2.new(1, -110, 0, 18),
			TextSize = 14,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		slot.sub = label(row, {
			Position = UDim2.fromOffset(12, 25),
			Size = UDim2.new(1, -110, 0, 16),
			TextColor3 = COLORS.dim,
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		slot.button = create("TextButton", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(70, 26),
			BackgroundColor3 = COLORS.off,
			Text = "",
			TextColor3 = COLORS.text,
			Font = Enum.Font.GothamMedium,
			TextSize = 12,
			AutoButtonColor = false,
		}, row)
		corner(slot.button, 6)
		connect(slot.button.MouseButton1Click, function()
			if slot.onClick then
				slot.onClick()
			end
		end)

		slots[index] = slot
	end

	return slots
end

---Fill a set of slots from a list of { title, sub, button, accent, onClick }.
---@param slots table
---@param items table
---@param emptyText string?
local function fillSlots(slots, items, emptyText)
	for index, slot in ipairs(slots) do
		local item = items[index]
		if not item and index == 1 and emptyText then
			slot.row.Visible = true
			slot.title.Text = emptyText
			slot.title.TextColor3 = COLORS.dim
			slot.sub.Text = ""
			slot.button.Visible = false
			slot.onClick = nil
		elseif item then
			slot.row.Visible = true
			slot.title.Text = item.title
			slot.title.TextColor3 = COLORS.text
			slot.sub.Text = item.sub
			slot.button.Visible = true
			slot.button.Text = item.button
			slot.button.BackgroundColor3 = item.accent and COLORS.accent or COLORS.off
			slot.button.TextColor3 = item.accent and COLORS.ink or COLORS.text
			slot.onClick = item.onClick
		else
			slot.row.Visible = false
			slot.onClick = nil
		end
	end
end

---Redraw the two lists when the list, the server or a friend answer changed.
function Whitelist.redraw()
	if not Whitelist.listed then
		return
	end

	local players = playersService:GetPlayers()
	local friendCount = 0
	for _ in pairs(Whitelist.friends) do
		friendCount = friendCount + 1
	end

	local signature = #players .. "|" .. friendCount .. "|" .. tostring(Settings.whitelistFriends)
	for id in pairs(Settings.whitelist) do
		signature = signature .. "|" .. id
	end

	if signature == Whitelist.signature then
		return
	end

	Whitelist.signature = signature

	local here = {}
	for _, player in ipairs(players) do
		if player ~= localPlayer then
			here[player.UserId] = player
		end
	end

	local listed = {}
	for id, name in pairs(Settings.whitelist) do
		local userId = tonumber(id)
		table.insert(listed, {
			title = name,
			sub = here[userId] and "In this server" or "Not here right now",
			button = "Remove",
			onClick = function()
				Whitelist.remove(userId)
			end,
		})
	end
	table.sort(listed, function(a, b)
		return string.lower(a.title) < string.lower(b.title)
	end)
	fillSlots(Whitelist.listed, listed, "Nobody yet")

	local server = {}
	for userId, player in pairs(here) do
		local isListed = Settings.whitelist[tostring(userId)] ~= nil
		local friend = Whitelist.friends[userId] == true
		local note = "@" .. player.Name
		if friend then
			note = note .. "  ·  friend"
		end

		table.insert(server, {
			title = player.DisplayName,
			sub = note,
			button = isListed and "Remove" or "Add",
			accent = not isListed,
			onClick = function()
				if isListed then
					Whitelist.remove(userId)
				else
					Whitelist.add(userId, player.Name)
				end
			end,
		})
	end
	table.sort(server, function(a, b)
		return string.lower(a.title) < string.lower(b.title)
	end)
	fillSlots(Whitelist.server, server, "Nobody else here")
end

-- Main.

---Everything that runs each frame.
local function onFrame()
	local now = os.clock()
	Combat.step(now)
	Movement.update(now - (Movement.lastFrame or now))
	Movement.lastFrame = now
	Gui.tick(now)

	-- Settings are written a moment after the last change, so a drag is saved once.
	if Config.dirty and now - Config.changedAt > 0.6 then
		Config.dirty = false
		Config.save()
	end
end

---Put everything away: connections, held keys and the window.
function Wjjck.detach()
	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end
	table.clear(connections)

	for _, connection in ipairs(Combat.selfConnections) do
		connection:Disconnect()
	end

	for character in pairs(Combat.enemies) do
		Combat.remove(character)
	end

	table.clear(Combat.active)
	Block.reset()
	if Config.dirty then
		Config.save()
	end

	Gui.animToken = (Gui.animToken or 0) + 1
	if Gui.gui then
		Gui.gui:Destroy()
	end

	if shared.Wjjck == Wjjck then
		shared.Wjjck = nil
	end
end

---Report a failure and put everything away.
---@param err string
local function onError(err)
	warn("[wjjck] failed: " .. tostring(err))
	warn(debug.traceback())
	Wjjck.detach()
end

---Load the settings, follow the enemies, build the window and start the frame loop.
local function start()
	Config.load()
	Combat.start()
	Whitelist.resolveAll()
	Movement.bind()
	Gui.build()

	-- A failing frame is reported once and put away, never left to flood the console.
	connect(runService.Heartbeat, function()
		local ok, err = xpcall(onFrame, debug.traceback)
		if not ok then
			onError(err)
		end
	end)

	shared.Wjjck = Wjjck
	Gui.notify("Wjjck💣 loaded")
end

xpcall(start, onError)
