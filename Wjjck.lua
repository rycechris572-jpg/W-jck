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
local FLAT = Vector3.new(1, 0, 1)

local DEFAULTS = {
	autoBlock = true,
	keyAutoBlock = "None",
	blockRange = 12,
	blockAim = 55,
	sideM1 = true,
	keySideM1 = "None",
	closeMode = true,
	closeRange = 15,
	closeDelay = 0,
	farMode = true,
	farRange = 40,
	farDelay = 0,
	keyMenu = "RightShift",
	lastTab = "Combat",
}

local COLORS = {
	bg = Color3.fromRGB(15, 10, 27),
	panel = Color3.fromRGB(26, 19, 44),
	side = Color3.fromRGB(21, 15, 36),
	accent = Color3.fromRGB(168, 85, 247),
	accentDark = Color3.fromRGB(109, 40, 217),
	text = Color3.fromRGB(242, 240, 250),
	dim = Color3.fromRGB(150, 141, 172),
	off = Color3.fromRGB(62, 54, 84),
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
	stats = { swings = 0, blocked = 0, sideM1 = 0 },
}
local Gui = { refreshers = {}, pages = {}, tabs = {}, orders = setmetatable({}, { __mode = "k" }) }
local connections = {}
local remoteCache = nil

for key, value in pairs(DEFAULTS) do
	Settings[key] = value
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

	Input.lastM1 = os.clock()
	task.delay(0.012, function()
		Input.lastM1 = 0
		Input.m1()
	end)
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
		return DASH_TYPES[id] == "SIDE" and "SIDE" or nil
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

	if r.dot < math.cos(math.rad(Settings.blockAim)) then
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
					if sideways >= SIDE_SIDEWAYS and grounded and not struck and not otherDash and not Combat.downed(record, now) and now - (record.hurtAt or 0) > 0.8 then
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

	-- A front or back dash is not a side dash: remember it so its speed is not read as one.
	if id and DASH_TYPES[id] and DASH_TYPES[id] ~= "SIDE" then
		record.otherDashAt = now
	end

	local kind = classify(track, id)
	if not kind or Combat.downed(record, now, (kind == "M1" or kind == "UPPER") and 0.35 or nil) then
		return
	end

	if kind == "SIDE" then
		Combat.startSide(record, now, "animation")
		return
	end

	-- Their hurt animation right after our own hit is a reaction, not a swing.
	if now - (record.hurtAt or 0) < 0.25 and now - Combat.ownSwingAt < 1.2 then
		return
	end

	if not Settings.autoBlock then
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

	Combat.stats.swings = Combat.stats.swings + 1
	local recent = Combat.recent
	recent[#recent + 1] = { at = now, id = id, t0 = entry.t0, entry = entry }
	if #recent > 8 then
		table.remove(recent, 1)
	end

	-- Judged right away, so a swing in range is blocked on this very frame.
	if not Combat.blockStep(entry, now, myRoot) then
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
			if entry.kind == "SIDE" then
				finished = Combat.sideStep(entry, now, myRoot)
			else
				finished = Combat.blockStep(entry, now, myRoot)
			end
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

-- Gui.

local TOGGLE_KEYS = {
	{ setting = "autoBlock", key = "keyAutoBlock", title = "Auto Block" },
	{ setting = "sideM1", key = "keySideM1", title = "Side Dash M1" },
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

---Change a setting, save it and refresh the control that shows it.
---@param key string
---@param value any
function Gui.set(key, value)
	Settings[key] = value
	Config.queue()
	local refresh = Gui.refreshers[key]
	if refresh then
		refresh()
	end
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
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 5) }, group)
	label(group, {
		Size = UDim2.new(1, 0, 0, 14),
		Text = title,
		TextColor3 = COLORS.dim,
		TextSize = 11,
		LayoutOrder = 1,
	})

	local body = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		LayoutOrder = 2,
	}, group)
	corner(body, 8)
	outline(body, Color3.new(1, 1, 1), 1, 0.9)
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

	Gui.refreshers[key] = refresh
	refresh()
	connect(pill.MouseButton1Click, function()
		Gui.set(key, not Settings[key])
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

	Gui.refreshers[key] = refresh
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

	Gui.refreshers[key] = refresh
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
		Position = UDim2.fromOffset(Gui.contentX, 76),
		Size = UDim2.new(1, -(Gui.contentX + 10), 1, -84),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = COLORS.accentDark,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, Gui.window)
	create("UIPadding", { PaddingRight = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8) }, frame)

	local grid = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, frame)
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
		create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, columns[index])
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

	local page = { name = name, frame = frame, columns = columns, button = button, bar = bar, text = text }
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

	return nil
end

---Build the window, its tabs and the button that opens it.
function Gui.build()
	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local width = math.clamp(viewport.X - 40, 460, 660)
	local height = math.clamp(viewport.Y - 90, 300, 380)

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
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = COLORS.bg,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Active = true,
	}, Gui.gui)
	corner(Gui.window, 10)
	outline(Gui.window, COLORS.accent, 1.5, 0.15)
	Gui.scale = create("UIScale", {}, Gui.window)
	Gui.open = true

	-- Backdrop: the user's own picture when there is one, a purple glow otherwise.
	local asset = backgroundAsset()
	if asset then
		create("ImageLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = asset,
			ImageTransparency = 0.45,
			ScaleType = Enum.ScaleType.Crop,
			ZIndex = 0,
		}, Gui.window)
	end
	local glow = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 0 }, Gui.window)
	create("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(46, 20, 84), Color3.fromRGB(12, 8, 22)),
		Transparency = NumberSequence.new(asset and 0.55 or 0.1, asset and 0.2 or 0.05),
		Rotation = 35,
	}, glow)

	-- Title bar, which also drags the window.
	local titleBar = create("Frame", { Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1, Active = true }, Gui.window)
	label(titleBar, {
		Position = UDim2.fromOffset(18, 6),
		Size = UDim2.fromOffset(200, 26),
		Text = "Wjjck💣",
		Font = Enum.Font.GothamBold,
		TextSize = 20,
	})
	create("Frame", {
		Position = UDim2.fromOffset(20, 34),
		Size = UDim2.fromOffset(26, 3),
		BackgroundColor3 = COLORS.accent,
		BorderSizePixel = 0,
	}, titleBar)
	label(titleBar, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 8),
		Size = UDim2.fromOffset(120, 16),
		Text = "WJJCK",
		TextColor3 = COLORS.dim,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Right,
	})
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
	label(Gui.window, {
		Position = UDim2.fromOffset(18, 52),
		Size = UDim2.fromOffset(100, 14),
		Text = "FEATURES",
		TextColor3 = COLORS.dim,
		Font = Enum.Font.GothamBold,
		TextSize = 10,
	})
	Gui.sidebar = create("Frame", {
		Position = UDim2.fromOffset(10, 74),
		Size = UDim2.new(0, 112, 1, -84),
		BackgroundTransparency = 1,
	}, Gui.window)
	create("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, Gui.sidebar)

	Gui.contentX = 136
	Gui.title = label(Gui.window, {
		Position = UDim2.fromOffset(Gui.contentX, 50),
		Size = UDim2.fromOffset(200, 22),
		Text = "Combat",
		Font = Enum.Font.GothamBold,
		TextSize = 16,
	})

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

	local side = Gui.panel(combat, "Side Dash M1", 2)
	Gui.toggle(side, "Enabled", "M1 on a side dash", "sideM1")
	Gui.keybind(side, "Toggle Key", "Backspace clears it", "keySideM1")

	local close = Gui.panel(combat, "Close Mode", 2)
	Gui.toggle(close, "Enabled", "Catches dashes right next to you", "closeMode")
	Gui.slider(close, "Range", "Studs", "closeRange", 3, 30, 1, function(value)
		return string.format("%d", value)
	end)
	Gui.slider(close, "Delay", "0ms is instant", "closeDelay", 0, 300, 5, function(value)
		return string.format("%dms", value)
	end)

	local far = Gui.panel(combat, "Far Mode", 2)
	Gui.toggle(far, "Enabled", "Catches dashes coming from range", "farMode")
	Gui.slider(far, "Range", "Studs", "farRange", 10, 80, 1, function(value)
		return string.format("%d", value)
	end)
	Gui.slider(far, "Delay", "0ms is instant", "farDelay", 0, 300, 5, function(value)
		return string.format("%dms", value)
	end)

	Gui.select(Gui.pages[Settings.lastTab] and Settings.lastTab or "Combat")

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

-- Main.

---Everything that runs each frame.
local function onFrame()
	local now = os.clock()
	Combat.step(now)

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
