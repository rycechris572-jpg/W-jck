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
	autoEvasive = false,
	evasiveDirection = "Back",
	evasiveDelay = 0,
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
	bg = Color3.fromRGB(9, 11, 17),
	panel = Color3.fromRGB(15, 19, 29),
	side = Color3.fromRGB(12, 15, 23),
	ink = Color3.fromRGB(244, 247, 253),
	accent = Color3.fromRGB(112, 176, 255),
	accentDark = Color3.fromRGB(168, 204, 255),
	text = Color3.fromRGB(240, 244, 252),
	dim = Color3.fromRGB(150, 164, 188),
	off = Color3.fromRGB(46, 54, 72),
}

-- State.
local localPlayer = playersService.LocalPlayer
local Wjjck = {}
local Settings = {}
local Config = { dirty = false, changedAt = 0 }
local Block = { down = false, untilAt = 0, pausedUntil = 0 }
local Input = { lastM1 = 0 }
-- Auto evasive state: the uppercut last seen coming, and the dash run it set off.
local Evasive = { armedAt = nil, run = nil, cooldownUntil = 0 }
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
	Block.pause(0.25)
	sendBlock(false)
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
function Combat.startSide(record, now, source)
	if not Settings.sideM1 or now - (record.sideAt or 0) < 0.3 or Combat.downed(record, now) then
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
		source = source,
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
		log(string.format("%s side dash (%s, %s): M1 after %.0f ms, d=%.1f", record.character.Name, zone, entry.source, (now - entry.detectedAt) * 1000, r.distance))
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
	if kind == "UPPER" then
		Evasive.arm(record, now)
	end

	if not kind or Combat.downed(record, now, (kind == "M1" or kind == "UPPER") and 0.35 or nil) then
		return
	end

	if kind == "SIDE" then
		Combat.startSide(record, now, "animation")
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

	if now - Combat.pollAt >= 0.025 then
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

-- Auto evasive.

-- Which key the game reads as the direction of the evasive dash.
local EVASIVE_KEYS = { Back = Enum.KeyCode.S, Left = Enum.KeyCode.A, Right = Enum.KeyCode.D }
local EVASIVE_DIRECTIONS = { "Back", "Left", "Right" }
-- An uppercut thrown from this close can launch us.
local EVASIVE_ARM_RANGE = 18
-- How long a seen uppercut can still launch us: its wind up, the launch itself and the ping.
local EVASIVE_ARM_WINDOW = 1.3
-- Seconds between dashes while ragdolled, and the longest one launch is dashed for.
local EVASIVE_RATE = 0.06
local EVASIVE_LIMIT = 1.8

---An enemy threw an uppercut: if it is near enough to launch us, be ready to dash out of the launch.
---@param record table
---@param now number
function Evasive.arm(record, now)
	if not Settings.autoEvasive then
		return
	end

	local myRoot = getMe()
	if myRoot and (record.root.Position - myRoot.Position).Magnitude <= EVASIVE_ARM_RANGE then
		Evasive.armedAt = now
	end
end

---Send one evasive dash in the chosen direction.
---@return boolean
function Evasive.send()
	local remote = getRemote()
	if not remote then
		return false
	end

	remote:FireServer({ Dash = EVASIVE_KEYS[Settings.evasiveDirection] or EVASIVE_KEYS.Back, Key = Enum.KeyCode.Q, Goal = "KeyPress" })
	return true
end

---Dash out of an uppercut launch: when we are ragdolled right after an uppercut was thrown at us, dash
---until the ragdoll is gone.
---@param now number
function Evasive.step(now)
	if not Settings.autoEvasive then
		Evasive.run = nil
		Evasive.armedAt = nil
		return
	end

	if not getMe() then
		Evasive.run = nil
		return
	end

	local down = Block.selfDown()
	local run = Evasive.run
	if not run then
		if not Evasive.armedAt then
			return
		end

		if now - Evasive.armedAt > EVASIVE_ARM_WINDOW then
			Evasive.armedAt = nil
			return
		end

		if not down or now < Evasive.cooldownUntil then
			return
		end

		-- Launched by the uppercut we saw: one uppercut starts one run.
		Evasive.armedAt = nil
		run = { startedAt = now, firstAt = now + Settings.evasiveDelay / 1000, nextAt = 0, sent = 0 }
		Evasive.run = run
		log(string.format("evasive: launched, %d ms delay", Settings.evasiveDelay))
	end

	if not down or now - run.startedAt > EVASIVE_LIMIT then
		log(string.format("evasive: done after %.2fs, %d dashes", now - run.startedAt, run.sent))
		Evasive.run = nil
		Evasive.cooldownUntil = now + 0.4
		return
	end

	if now >= run.firstAt and now >= run.nextAt then
		run.nextAt = now + EVASIVE_RATE
		if Evasive.send() then
			run.sent = run.sent + 1
		end
	end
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

-- A group of rows under a small heading, in one of the two columns of a page.

---@param page table
---@param title string
---@param column number 1 or 2
---@return Frame
function Gui.panel(page, title, column)
	local parent = page.columns[column]
	local group = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = Gui.nextOrder(parent),
	}, parent)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, group)

	local header = create("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, group)
	label(header, {
		Position = UDim2.fromOffset(4, 0),
		Size = UDim2.new(1, -30, 1, 0),
		Text = title,
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
	})
	local body = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.42,
		BorderSizePixel = 0,
		LayoutOrder = 2,
	}, group)
	corner(body, 10)
	outline(body, Color3.new(1, 1, 1), 1, 0.92)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }, body)

	return body
end

---A row with a title and a small line under it; the control goes on the right.
---@param body Frame
---@param title string
---@param subtitle string?
---@return Frame
function Gui.row(body, title, subtitle)
	local order = Gui.nextOrder(body)
	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, subtitle and 48 or 38),
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, body)

	if order > 1 then
		create("Frame", {
			Size = UDim2.new(1, -20, 0, 1),
			Position = UDim2.fromOffset(10, 0),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.93,
			BorderSizePixel = 0,
		}, row)
	end

	label(row, {
		Position = UDim2.fromOffset(12, subtitle and 7 or 0),
		Size = UDim2.new(1, -170, 0, subtitle and 18 or 38),
		Text = title,
		TextSize = 14,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	if subtitle then
		label(row, {
			Position = UDim2.fromOffset(12, 25),
			Size = UDim2.new(1, -170, 0, 16),
			Text = subtitle,
			TextColor3 = COLORS.dim,
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
	end

	return row
end

---An on and off switch bound to a setting.
---@param body Frame
---@param title string
---@param subtitle string?
---@param key string
function Gui.toggle(body, title, subtitle, key)
	local row = Gui.row(body, title, subtitle)
	local pill = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(44, 24),
		BackgroundColor3 = COLORS.off,
		Text = "",
		AutoButtonColor = false,
	}, row)
	corner(pill, 12)
	local knob = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
	}, pill)
	corner(knob, 9)

	local function refresh()
		local on = Settings[key] == true
		local info = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		tweenService:Create(pill, info, { BackgroundColor3 = on and COLORS.accent or COLORS.off }):Play()
		tweenService:Create(knob, info, { Position = on and UDim2.new(0, 23, 0.5, 0) or UDim2.new(0, 3, 0.5, 0) }):Play()
	end

	Gui.bindRefresh(key, refresh)
	refresh()
	connect(pill.MouseButton1Click, function()
		Gui.set(key, not Settings[key])
	end)
end

---A button that steps through a short list of values for a setting.
---@param body Frame
---@param title string
---@param subtitle string?
---@param key string
---@param options table
function Gui.choice(body, title, subtitle, key, options)
	local row = Gui.row(body, title, subtitle)
	local button = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(84, 26),
		BackgroundColor3 = COLORS.off,
		Text = "",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		AutoButtonColor = false,
	}, row)
	corner(button, 6)

	local function refresh()
		button.Text = tostring(Settings[key])
	end

	Gui.bindRefresh(key, refresh)
	refresh()
	connect(button.MouseButton1Click, function()
		local index = table.find(options, Settings[key]) or 0
		Gui.set(key, options[index % #options + 1])
	end)
end

---A button that captures the next key pressed. Backspace clears it, Escape cancels.
---@param body Frame
---@param title string
---@param subtitle string?
---@param key string
function Gui.keybind(body, title, subtitle, key)
	local row = Gui.row(body, title, subtitle)
	local button = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(84, 26),
		BackgroundColor3 = COLORS.off,
		Text = "",
		TextColor3 = COLORS.text,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		AutoButtonColor = false,
	}, row)
	corner(button, 6)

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
	local row = Gui.row(body, title, subtitle)
	local control = create("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(150, 26),
		BackgroundTransparency = 1,
	}, row)
	local valueLabel = label(control, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(54, 16),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 12,
	})
	local hit = create("TextButton", {
		Size = UDim2.fromOffset(92, 26),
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
		Size = UDim2.fromOffset(13, 13),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 7)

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

---Add a tab with a page of two columns.
---@param name string
---@return table
function Gui.addTab(name)
	local frame = create("ScrollingFrame", {
		Position = UDim2.fromOffset(Gui.contentX, 66),
		Size = UDim2.new(1, -(Gui.contentX + 12), 1, -76),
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
		Size = UDim2.new(1, 0, 0, 34),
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
		tweenService:Create(page.button, TweenInfo.new(0.12), { BackgroundTransparency = selected and 0.35 or 1 }):Play()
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

-- Art: the two cats, drawn as sprite sheets and written next to the config the first time they are needed.
-- The top cat is two frames (eyes open, blinking); the sleeping cat is eight frames of breathing and z's.
local ART = {
	top = table.concat({
		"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",
	}, ""),
	sleep = table.concat({
		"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",
		"5dyDdgAAAABJRU5ErkJggg==",
	}, ""),
	bg = table.concat({
		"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",
		"lRERESqmZmCv/Z",
	}, ""),
}

---Write a sprite sheet to disk and return the asset to show it, or nil when the executor cannot.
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
	local path = CONFIG_FOLDER .. "/art_" .. name .. "_3." .. (extension or "png")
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

---Draw a small cat head peeking over the top edge of the window; it blinks now and then.
---@return table Pieces that the animation loop moves.
function Gui.topCatShapes()
	local cat = create("Frame", {
		Name = "Cat",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(124, 58),
		BackgroundTransparency = 1,
		ZIndex = 5,
	}, Gui.gui)

	for _, side in ipairs({ -1, 1 }) do
		local ear = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(62 + side * 29, 17),
			Size = UDim2.fromOffset(24, 24),
			Rotation = 45,
			BackgroundColor3 = COLORS.ink,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, cat)
		corner(ear, 5)
		outline(ear, COLORS.accent, 1.5, 0.1)
		local inner = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(10, 10),
			BackgroundColor3 = COLORS.accentDark,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, ear)
		corner(inner, 3)
	end

	local head = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(94, 44),
		BackgroundColor3 = COLORS.ink,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, cat)
	corner(head, 22)
	outline(head, COLORS.accent, 1.5, 0.1)

	local eye = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.3, 0.42),
		Size = UDim2.fromOffset(11, 16),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, head)
	corner(eye, 6)
	local glint = create("Frame", {
		Position = UDim2.fromOffset(5, 3),
		Size = UDim2.fromOffset(4, 4),
		BackgroundColor3 = COLORS.text,
		BorderSizePixel = 0,
		ZIndex = 8,
	}, eye)
	corner(glint, 2)

	local wink = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.7, 0.5),
		Size = UDim2.fromOffset(13, 3),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, head)
	corner(wink, 2)

	local nose = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.64),
		Size = UDim2.fromOffset(6, 4),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
		ZIndex = 7,
	}, head)
	corner(nose, 2)

	for _, side in ipairs({ -1, 1 }) do
		local paw = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, side * 36, 1, 2),
			Size = UDim2.fromOffset(28, 14),
			BackgroundColor3 = COLORS.ink,
			BorderSizePixel = 0,
			ZIndex = 8,
		}, cat)
		corner(paw, 7)
		outline(paw, COLORS.accent, 1.5, 0.1)
	end

	Gui.cat = cat
	return { eye = eye }
end

---Draw a cat asleep in the corner of the window, with a tail, closed eyes and rising z's.
---@return table Pieces that the animation loop moves.
function Gui.sleepingCatShapes()
	local holder = create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 14, 1, -10),
		Size = UDim2.fromOffset(104, 70),
		BackgroundTransparency = 1,
		ZIndex = 3,
	}, Gui.window)

	local tail = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(92, 56),
		Size = UDim2.fromOffset(30, 9),
		Rotation = -18,
		BackgroundColor3 = COLORS.ink,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, holder)
	corner(tail, 5)
	outline(tail, COLORS.accent, 1.2, 0.15)

	local body = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromOffset(58, 66),
		Size = UDim2.fromOffset(72, 32),
		BackgroundColor3 = COLORS.ink,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, holder)
	corner(body, 16)
	outline(body, COLORS.accent, 1.2, 0.15)
	local breath = create("UIScale", {}, body)

	local head = create("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromOffset(4, 66),
		Size = UDim2.fromOffset(36, 28),
		BackgroundColor3 = COLORS.ink,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, holder)
	corner(head, 14)
	outline(head, COLORS.accent, 1.2, 0.15)

	for _, x in ipairs({ 10, 30 }) do
		local ear = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(x, 40),
			Size = UDim2.fromOffset(12, 12),
			Rotation = 45,
			BackgroundColor3 = COLORS.ink,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, holder)
		corner(ear, 3)
		outline(ear, COLORS.accent, 1.2, 0.15)
	end

	for _, x in ipairs({ 0.3, 0.7 }) do
		local eye = create("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(x, 0.5),
			Size = UDim2.fromOffset(8, 2),
			BackgroundColor3 = COLORS.accent,
			BorderSizePixel = 0,
			ZIndex = 6,
		}, head)
		corner(eye, 1)
	end

	local paw = create("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromOffset(34, 68),
		Size = UDim2.fromOffset(14, 8),
		BackgroundColor3 = COLORS.accentDark,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, holder)
	corner(paw, 4)

	local zs = {}
	for index, text in ipairs({ "z", "Z", "z" }) do
		zs[index] = label(holder, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(40, 24),
			Size = UDim2.fromOffset(18, 18),
			Text = text,
			TextColor3 = COLORS.accent,
			TextTransparency = 1,
			Font = Enum.Font.GothamBold,
			TextSize = 10 + index * 3,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 7,
		})
	end

	Gui.sleeper = holder
	return { breath = breath, zs = zs }
end

---The cat that peeks over the top edge of the window: the drawn sheet, or shapes when it cannot load.
---@return table
function Gui.topCat()
	local asset = artAsset("top", ART.top)
	if not asset then
		return Gui.topCatShapes()
	end

	local image = create("ImageLabel", {
		Name = "Cat",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(132, 74),
		BackgroundTransparency = 1,
		Image = asset,
		ImageRectSize = Vector2.new(220, 124),
		ImageRectOffset = Vector2.new(0, 0),
		ZIndex = 5,
	}, Gui.gui)
	Gui.cat = image
	return { image = image }
end

---The cat asleep in the corner of the window.
---@return table
function Gui.sleepingCat()
	local asset = artAsset("sleep", ART.sleep)
	if not asset then
		return Gui.sleepingCatShapes()
	end

	local image = create("ImageLabel", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 14, 1, -10),
		Size = UDim2.fromOffset(105, 67),
		BackgroundTransparency = 1,
		Image = asset,
		ImageRectSize = Vector2.new(150, 96),
		ImageRectOffset = Vector2.new(0, 0),
		ZIndex = 3,
	}, Gui.window)
	return { image = image, frames = 8 }
end

---Keep the two cats alive: blinking, breathing and rising z's, until the window is gone.
---@param top table
---@param sleeper table
function Gui.animate(top, sleeper)
	Gui.animToken = (Gui.animToken or 0) + 1
	local token = Gui.animToken
	if sleeper.image then
		task.spawn(function()
			local blinkAt = os.clock() + 3
			while Gui.gui and Gui.gui.Parent and Gui.animToken == token do
				local now = os.clock()
				if Gui.window.Visible then
					local frame = math.floor(now / 0.2) % sleeper.frames
					sleeper.image.ImageRectOffset = Vector2.new(frame * 150, 0)
					if top.image then
						local blinking = now >= blinkAt and now < blinkAt + 0.14
						top.image.ImageRectOffset = Vector2.new(blinking and 220 or 0, 0)
						if now >= blinkAt + 0.14 then
							blinkAt = now + 2.5 + math.random() * 3
						end
					end
				end

				task.wait(0.05)
			end
		end)
		return
	end

	task.spawn(function()
		local phase = 0
		while Gui.gui and Gui.gui.Parent and Gui.animToken == token do
			phase = phase + 1
			if Gui.window.Visible then
				local z = sleeper.zs[(phase - 1) % 3 + 1]
				z.Position = UDim2.fromOffset(40, 24)
				z.TextTransparency = 0.15
				tweenService:Create(z, TweenInfo.new(2.1, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), {
					Position = UDim2.fromOffset(54 + (phase % 2) * 8, -8),
					TextTransparency = 1,
				}):Play()

				tweenService:Create(sleeper.breath, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
					Scale = phase % 2 == 1 and 1.07 or 1,
				}):Play()

				if phase % 5 == 0 then
					tweenService:Create(top.eye, TweenInfo.new(0.08), { Size = UDim2.fromOffset(11, 2) }):Play()
					task.delay(0.16, function()
						if top.eye.Parent then
							tweenService:Create(top.eye, TweenInfo.new(0.1), { Size = UDim2.fromOffset(11, 16) }):Play()
						end
					end)
				end
			end

			task.wait(0.7)
		end
	end)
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
			Size = UDim2.new(1, 0, 0, 26),
			Position = UDim2.fromOffset(12, 0),
			Text = string.upper(title),
			TextColor3 = COLORS.accent,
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
	local row = Gui.row(body, title, nil)
	local value = label(row, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(90, 20),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COLORS.accent,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
	})
	table.insert(Gui.stats, { label = value, read = read })
end

---Build the window, its tabs and the button that opens it.
function Gui.build()
	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local width = math.clamp(viewport.X - 40, 480, 760)
	local height = math.clamp(viewport.Y - 110, 320, 450)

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
	outline(Gui.window, COLORS.accent, 1.5, 0.3)
	Gui.scale = create("UIScale", {}, Gui.window)
	Gui.open = true

	-- Backdrop: a picture on the right that fades into the dark window, or a soft glow when there is none.
	local asset = backgroundAsset()
	if asset then
		local picture = create("ImageLabel", {
			AnchorPoint = Vector2.new(1, 0.28),
			Position = UDim2.fromScale(1, 0.28),
			Size = UDim2.fromOffset(width * 0.82, width * 0.82),
			BackgroundTransparency = 1,
			Image = asset,
			ImageTransparency = 0,
			ScaleType = Enum.ScaleType.Crop,
			ZIndex = 0,
		}, Gui.window)
		create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.25, 0.55),
				NumberSequenceKeypoint.new(0.6, 0.1),
				NumberSequenceKeypoint.new(1, 0),
			}),
		}, picture)
		local shade = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = COLORS.bg, BackgroundTransparency = 0.6, BorderSizePixel = 0, ZIndex = 0 }, Gui.window)
		create("UIGradient", { Transparency = NumberSequence.new(0.2, 0.9), Rotation = 0 }, shade)
	end

	-- Title bar, which also drags the window.
	local titleBar = create("Frame", { Size = UDim2.new(1, 0, 0, 58), BackgroundTransparency = 1, Active = true }, Gui.window)
	local logo = label(titleBar, {
		Position = UDim2.fromOffset(20, 6),
		Size = UDim2.fromOffset(180, 30),
		Text = "WJJCK",
		Font = Enum.Font.GothamBlack,
		TextSize = 26,
	})
	create("UIGradient", { Color = ColorSequence.new(COLORS.text, COLORS.accent) }, logo)
	label(titleBar, {
		Position = UDim2.fromOffset(22, 36),
		Size = UDim2.fromOffset(160, 14),
		Text = "stay ahead.",
		TextColor3 = COLORS.accent,
		Font = Enum.Font.GothamMedium,
		TextSize = 11,
	})

	local pill = create("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -58, 0, 14),
		Size = UDim2.fromOffset(122, 28),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, titleBar)
	corner(pill, 14)
	outline(pill, COLORS.accent, 1, 0.6)
	Gui.dot = create("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.fromOffset(9, 9),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
	}, pill)
	corner(Gui.dot, 5)
	Gui.status = label(pill, {
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -78, 1, 0),
		Text = "Ready",
		TextSize = 12,
	})
	label(pill, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 0),
		Size = UDim2.fromOffset(44, 28),
		Text = "v1.0.0",
		TextColor3 = COLORS.dim,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Right,
	})

	local closeButton = create("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 14),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Text = "x",
		TextColor3 = COLORS.accent,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		AutoButtonColor = false,
	}, titleBar)
	corner(closeButton, 14)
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

	-- Sidebar.
	Gui.sidebar = create("Frame", {
		Position = UDim2.fromOffset(12, 68),
		Size = UDim2.new(0, 124, 0, 160),
		BackgroundTransparency = 1,
	}, Gui.window)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 5) }, Gui.sidebar)
	create("Frame", {
		Position = UDim2.fromOffset(146, 72),
		Size = UDim2.new(0, 1, 1, -90),
		BackgroundColor3 = COLORS.accent,
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
	}, Gui.window)

	Gui.contentX = 158
	-- Pages report their name here; it is not shown, the sidebar already says where you are.
	Gui.title = create("TextLabel", { Visible = false, Text = "" }, Gui.window)

	-- Home.
	local home = Gui.addTab("Home")
	local banner = create("Frame", {
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.4,
		BorderSizePixel = 0,
		LayoutOrder = 1,
	}, home.stack)
	corner(banner, 12)
	outline(banner, COLORS.accent, 1, 0.7)
	label(banner, {
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.fromOffset(30, 56),
		Text = "",
		TextSize = 22,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	label(banner, {
		Position = UDim2.fromOffset(54, 9),
		Size = UDim2.new(1, -70, 0, 20),
		Text = "welcome back.",
		Font = Enum.Font.GothamBold,
		TextSize = 16,
	})
	label(banner, {
		Position = UDim2.fromOffset(54, 30),
		Size = UDim2.new(1, -70, 0, 16),
		Text = "stay ahead, stay dangerous.",
		TextColor3 = COLORS.dim,
		TextSize = 12,
	})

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

	local evasive = Gui.panel(movement, "Auto Evasive", 2)
	Gui.toggle(evasive, "Evasive On Uppercut", "Dashes out of an uppercut launch", "autoEvasive")
	Gui.choice(evasive, "Direction", "Which way it dashes", "evasiveDirection", EVASIVE_DIRECTIONS)
	Gui.slider(evasive, "Delay", "0ms is instant", "evasiveDelay", 0, 300, 10, function(value)
		return value <= 0 and "Instant" or string.format("%dms", value)
	end)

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
	local settings = Gui.addTab("Settings")
	local menu = Gui.panel(settings, "Menu", 1)
	Gui.keybind(menu, "Menu Key", "Opens and closes the window", "keyMenu")

	-- The cats: one peeks over the top edge, one sleeps in the corner.
	local top = Gui.topCat()
	local sleeper = Gui.sleepingCat()
	Gui.animate(top, sleeper)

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

---Keep the cat on the window, the status pill and the live values up to date.
---@param now number
function Gui.tick(now)
	if not (Gui.window and Gui.cat) then
		return
	end

	local window = Gui.window
	Gui.cat.Visible = window.Visible
	Gui.cat.Position = UDim2.fromOffset(window.AbsolutePosition.X + window.AbsoluteSize.X / 2, window.AbsolutePosition.Y + 16)

	if now - (Gui.tickAt or 0) < 0.25 then
		return
	end

	Gui.tickAt = now
	Whitelist.redraw()
	local armed = Settings.autoBlock or Settings.sideM1 or Settings.bdcM1 or Settings.shoveM1 or Settings.consecBlock
	Gui.status.Text = armed and "Armed" or "Idle"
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
	Evasive.step(now)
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
