--[[
=========================================================
  TTD • TRADE SCAM v2  (Instant-Accept / Decline-Lock)
  Toilet Tower Defense
---------------------------------------------------------
  พฤติกรรม
   • เปิดโหมด → หน้าต่างเทรดโผล่ = ยิง Accept ครั้งเดียว
   • มีสัญญาณ/การเปลี่ยนสถานะใด ๆ = ยิงกลับในเฟรมถัดไป
   • นับถอยหลัง 3-2-1 = ยิงทุกเฟรม (burst) → decline ไม่ติด
   • โหมด Smart = ตามเหตุการณ์ / Hard = ยิงตลอดเวลาที่เทรด
---------------------------------------------------------
  ถ้าหา remote ไม่เจอ: เปิดหน้าต่างเทรด → กด "สแกนใหม่"
  หรือ addAccept("ชื่อRemote", {args}) ที่ท้ายไฟล์
=========================================================
]]

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")

local LP = Players.LocalPlayer
local PG = LP:WaitForChild("PlayerGui")

local CFG = {
	Enabled     = false,
	Mode        = "Smart",     -- "Smart" = ตามเหตุการณ์ | "Hard" = ยิงตลอด
	Cooldown    = 0.03,        -- ระยะห่างขั้นต่ำระหว่างการยิง (วินาที)
	Heartbeat   = 0.25,        -- ยิงสำรองทุกกี่วินาที (โหมด Smart)
	HoldAfter   = 0.7,         -- ยิงต่ออีกกี่วิหลังหน้าต่างเทรดปิด
	AcceptPat   = { "accept", "confirm", "ready", "agree", "lock" },
	DeclinePat  = { "decline", "cancel", "deny" },
	TradeHint   = { "trade", "trading" },
	Args        = {},          -- [ชื่อRemote] = {arg1, arg2,...}
}

local S = {
	Accept   = {},   -- remote ที่ใช้ยิงยอมรับ
	Watch    = {},   -- remote ที่ใช้ดักฟังสัญญาณ
	Fired    = 0,
	LastFire = 0,
	LastBeat = 0,
	WantFire = false,
	HoldTill = 0,
	UiSeen   = 0,
	Countdown= false,
	Busy     = {},
}

------------------------------------------------------------
local function log(m, c)
	if _G.__TS_LOG then _G.__TS_LOG(m, c) end
	print("[TTD-SCAM] " .. tostring(m))
end

local function hit(name, list)
	local n = string.lower(name)
	for _, p in ipairs(list) do
		if string.find(n, p, 1, true) then return true end
	end
	return false
end

local function tradeRelated(name, inst)
	if hit(name, CFG.TradeHint) then return true end
	local p, d = inst.Parent, 0
	while p and p ~= ReplicatedStorage and d < 4 do
		if hit(p.Name, CFG.TradeHint) then return true end
		p, d = p.Parent, d + 1
	end
	return false
end

local function isShown(g)
	local ok, v = pcall(function() return g.Visible end)
	if ok and type(v) == "boolean" then return v end
	local ok2, e = pcall(function() return g.Enabled end)
	if ok2 then return e == true end
	return false
end

------------------------------------------------------------
-- สแกน remote
------------------------------------------------------------
local function scanRemotes()
	S.Accept, S.Watch = {}, {}
	for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") or d:IsA("UnreliableRemoteEvent") then
			if tradeRelated(d.Name, d) then
				table.insert(S.Watch, d)
				if hit(d.Name, CFG.AcceptPat) then
					table.insert(S.Accept, d)
					log("accept: " .. d:GetFullName(), Color3.fromRGB(110, 220, 120))
				end
			end
			-- ดักฟังทุก event ที่เกี่ยวกับเทรด → ให้ยิงกลับทันที
			if d:IsA("RemoteEvent") or d:IsA("UnreliableRemoteEvent") then
				d.OnClientEvent:Connect(function()
					if CFG.Enabled then S.WantFire = true end
				end)
			end
		end
	end
	if #S.Accept == 0 then
		log("ยังไม่พบ accept remote — เปิดหน้าต่างเทรดแล้วกดสแกนใหม่", Color3.fromRGB(255, 165, 80))
	end
end

------------------------------------------------------------
-- ยิง
------------------------------------------------------------
local function fireOne(r)
	if not r or not r.Parent then return end
	local args = CFG.Args[r.Name] or {}
	if r:IsA("RemoteFunction") then
		if S.Busy[r] then return end
		S.Busy[r] = true
		task.spawn(function()
			pcall(function() r:InvokeServer(table.unpack(args)) end)
			task.wait(0.1)
			S.Busy[r] = nil
		end)
	else
		pcall(function() r:FireServer(table.unpack(args)) end)
	end
	S.Fired += 1
end

local function pump()
	local now = os.clock()
	if now - S.LastFire < CFG.Cooldown then return end
	S.LastFire = now
	for _, r in ipairs(S.Accept) do fireOne(r) end
end

------------------------------------------------------------
-- ตรวจ GUI: หน้าต่างเทรด / ตัวเลขนับถอยหลัง
------------------------------------------------------------
local function scanUI()
	local trade, countdown = false, false
	for _, d in ipairs(PG:GetDescendants()) do
		local isGui = d:IsA("GuiObject") or d:IsA("ScreenGui")
		if isGui and isShown(d) then
			if hit(d.Name, CFG.TradeHint) then trade = true end
			if d:IsA("TextLabel") or d:IsA("TextButton") then
				local t = d.Text
				if #t <= 3 and string.match(t, "^%s*%d%s*$") then countdown = true end
				if hit(d.Name, { "countdown", "count", "timer" }) then countdown = true end
			end
		end
	end
	S.Countdown = countdown
	if trade then
		if os.clock() - S.UiSeen > 1 then
			-- เพิ่งเปิดหน้าต่าง → ยิงครั้งเดียว
			S.WantFire = true
			log("หน้าต่างเทรดเปิด → ยอมรับทันที", Color3.fromRGB(90, 220, 150))
		end
		S.UiSeen = os.clock()
		S.HoldTill = os.clock() + CFG.HoldAfter
	end
end

task.spawn(function()
	while true do
		task.wait(0.08)
		if CFG.Enabled then
			scanUI()
			if #S.Accept == 0 then
				scanRemotes()
				task.wait(1.5)
			end
			local open = (os.clock() - S.UiSeen) < 0.6
			if not open and os.clock() > S.HoldTill then S.Countdown = false end
		end
		if _G.__TS_TICK then _G.__TS_TICK() end
	end
end)

------------------------------------------------------------
-- ตัวยิงหลัก (ทุกเฟรม)
------------------------------------------------------------
RunService.RenderStepped:Connect(function()
	if not CFG.Enabled or #S.Accept == 0 then return end
	local active = (os.clock() - S.UiSeen < 0.6) or os.clock() < S.HoldTill
	if not active then return end

	if CFG.Mode == "Hard" or S.Countdown then
		pump()                                   -- burst ทุกเฟรม
		return
	end
	if S.WantFire then
		S.WantFire = false
		pump()                                   -- ยิงตอบเหตุการณ์ทันที
		return
	end
	if os.clock() - S.LastBeat > CFG.Heartbeat then
		S.LastBeat = os.clock()
		pump()
	end
end)
