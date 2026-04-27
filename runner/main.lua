

display.setStatusBar(display.HiddenStatusBar)
local physics = require("physics")
physics.start()
physics.setGravity(0, 50)
physics.setDrawMode("normal")

local CX, CY = display.contentCenterX, display.contentCenterY
local W, H  = display.contentWidth, display.contentHeight
math.randomseed(os.time())
local isSimulator = (system.getInfo("environment") == "simulator")

------------------------------------------------------------
-- ESCALAS TABLETA
------------------------------------------------------------
local minSide = math.min(W, H)
local UI_MARGIN   = math.floor(minSide * 0.03)
local BTN_SIZE    = math.max(92, math.floor(minSide * 0.14))
local HUD_SIZE    = math.max(22, math.floor(minSide * 0.05))
local PLAYER_W    = math.max(44, math.floor(minSide * 0.06))
local PLAYER_H    = math.max(58, math.floor(minSide * 0.08))
local COIN_R      = math.max(12, math.floor(minSide * 0.018))
local ENEMY_W     = math.max(44, math.floor(minSide * 0.065))
local ENEMY_H     = math.max(30, math.floor(minSide * 0.045))
local PLATFORM_H  = math.max(18, math.floor(minSide * 0.026))
local GROUND_Y    = math.floor(H * 0.74)

------------------------------------------------------------
-- REGLAS
------------------------------------------------------------
local TARGET_SCORE, COIN_SCORE, STOMP_SCORE, HIT_PENALTY = 100, 1, 2, 5
local score, lives, state = 0, 3, "playing"
local timeLeft = 60
local maxScore = 0
local paused = false

------------------------------------------------------------
-- AUDIO
------------------------------------------------------------
audio.reserveChannels(3)
local sndJump    = audio.loadSound("jump.mp3")
local sndCollect = audio.loadSound("collect.mp3")
local music      = audio.loadStream("fondo.mp3")
audio.setVolume(0.35, { channel=1 })
audio.setVolume(0.85, { channel=2 })
audio.setVolume(0.75, { channel=3 })
pcall(function() audio.play(music, { channel=1, loops=-1 }) end)

------------------------------------------------------------
-- GRUPOS + HUD
------------------------------------------------------------
local gWorld, gUI = display.newGroup(), display.newGroup()
local bg = display.newRect(gWorld, CX, CY, W, H)
bg:setFillColor(0.06, 0.08, 0.14)

local hud = display.newText({
    parent=gUI,
    text="Score: 0/100    Lives: 3",
    x=UI_MARGIN,
    y=H * 0.12,   
    font=native.systemFontBold,
    fontSize=HUD_SIZE
})
hud.anchorX, hud.anchorY = 0,0

local helpTxt = display.newText({ parent=gUI, text="Controles: ◀ ▶ | ▲ doble salto", x=CX, y=H-UI_MARGIN*0.8,
    width=W*0.96, font=native.systemFont, fontSize=math.max(18, math.floor(HUD_SIZE*0.72)), align="center" })
helpTxt.anchorY=1; helpTxt:setFillColor(1,1,1,0.85)

local function updateHUD()
    hud.text = ("Score: %d/%d    Lives: %d   Max:%d   Time:%d"):format(score, TARGET_SCORE, lives, maxScore, math.floor(timeLeft))
end

------------------------------------------------------------
-- CAMARA / INPUT
------------------------------------------------------------
local cameraX, scrollSpeed = 0, math.floor(W*0.18)
local function setCamera(x) cameraX=x; gWorld.x=-cameraX end
local move, keys = {left=false,right=false}, {left=false,right=false}

-- Botones touch
local function makeBtn(label,x,y)
    local g=display.newGroup(); gUI:insert(g)
    local btn=display.newRoundedRect(g,x,y,BTN_SIZE,BTN_SIZE,math.floor(BTN_SIZE*0.22))
    btn:setFillColor(0,0,0,0.28); btn.strokeWidth=3; btn:setStrokeColor(1,1,1,0.35)
    local t=display.newText({parent=g,text=label,x=x,y=y,font=native.systemFontBold,fontSize=math.floor(BTN_SIZE*0.48)})
    t:setFillColor(1,1,1,0.95); return btn
end
local baseY=H-UI_MARGIN-BTN_SIZE*0.72-(helpTxt.height*0.15)
local btnLeft,btnRight,btnJump=makeBtn("◀",UI_MARGIN+BTN_SIZE*0.75,baseY),
    makeBtn("▶",UI_MARGIN+BTN_SIZE*1.95,baseY),
    makeBtn("▲",W-UI_MARGIN-BTN_SIZE*0.75,baseY)

local function bindHold(btn,key)
    btn:addEventListener("touch",function(e)
        if state~="playing" then return true end
        if e.phase=="began" then display.getCurrentStage():setFocus(e.target); move[key]=true; e.target:setFillColor(0,0,0,0.45)
        elseif e.phase=="ended" or e.phase=="cancelled" then display.getCurrentStage():setFocus(nil); move[key]=false; e.target:setFillColor(0,0,0,0.28) end
        return true
    end)
end
bindHold(btnLeft,"left"); bindHold(btnRight,"right")

------------------------------------------------------------
-- PLAYER
------------------------------------------------------------
local player=display.newRoundedRect(gWorld,160,GROUND_Y-PLAYER_H,PLAYER_W,PLAYER_H,math.floor(PLAYER_W*0.25))
player:setFillColor(0.95,0.62,0.18)
physics.addBody(player,"dynamic",{density=1.0,friction=0.0,bounce=0.0})
player.isFixedRotation=true; player.isPlayer=true
player.groundContacts,player.onGround=0,false
player.maxJumps,player.jumpsLeft=2,2
local COYOTE_TIME=0.12; player.coyote=0; player.invul=0
local MOVE_SPEED=math.floor(W*0.22); local JUMP_VY=-math.floor(H*0.95)

------------------------------------------------------------
-- WORLD ARRAYS + GENERACION
------------------------------------------------------------
local platforms,coins,enemies={}, {}, {}
local CHUNK_W=math.floor(W*0.42)
local function removeObj(o) if o and o.removeSelf then o:removeSelf() end end
local function addPlatform(x,y,w,h,kind)
    local r=display.newRect(gWorld,x+w*0.5,y+h*0.5,w,h); r:setFillColor(0.22,0.24,0.34)
    physics.addBody(r,"static",{friction=0.95,bounce=0.0}); r.kind=kind or "platform"; r.isPlatform=true
    platforms[#platforms+1]=r; return r
end
local function addCoin(x,y)
    local c=display.newCircle(gWorld,x,y,COIN_R); c:setFillColor(1,0.85,0.25)
    physics.addBody(c,"static",{isSensor=true,radius=COIN_R}); c.isCoin=true; coins[#coins+1]=c; return c
end
local function addEnemy(xMin,xMax,y)
    local e=display.newRoundedRect(gWorld,xMin,y-ENEMY_H*0.5,ENEMY_W,ENEMY_H,math.floor(ENEMY_H*0.3))
    e:setFillColor(0.85,0.25,0.3); physics.addBody(e,"kinematic",{bounce=0.0,friction=0.0})
    e.isEnemy=true; e.xMin,e.xMax=xMin,xMax; e.dir=1; e.speed=math.random(math.floor(W*0.07),math.floor(W*0.11))
    enemies[#enemies+1]=e; return e
end

local function addPowerUp(x,y)
    local p=display.newCircle(gWorld,x,y,COIN_R*1.2)
    p:setFillColor(0.3,0.9,1)
    physics.addBody(p,"static",{isSensor=true,radius=COIN_R*1.2})
    p.isPowerUp=true
    return p
end


local function buildChunk(startX)
    local gaps=math.random(1,2); local last=startX
    for _=1,gaps do local gapW=math.random(math.floor(W*0.07),math.floor(W*0.12))
        local segW=math.random(math.floor(W*0.12),math.floor(W*0.22))
        addPlatform(last,GROUND_Y,segW,H-GROUND_Y,"ground"); last=last+segW+gapW end
    if last<startX+CHUNK_W then addPlatform(last,GROUND_Y,(startX+CHUNK_W)-last,H-GROUND_Y,"ground") end
        local elevCount = math.random(1,3)
    for _=1,elevCount do
        local pw = math.random(math.floor(W*0.10), math.floor(W*0.18))
        local px = math.random(startX + math.floor(W*0.06), startX + CHUNK_W - math.floor(W*0.06) - pw)
        local py = math.random(math.floor(H*0.44), math.floor(H*0.64))
        addPlatform(px, py, pw, PLATFORM_H, "ledge")

        local per = (pw < math.floor(W*0.13)) and 2 or 3
        for i=1,per do
            local cx = px + 20 + (i-1) * ((pw-40)/math.max(1,(per-1)))
            local cy = py - math.random(math.floor(H*0.05), math.floor(H*0.08))
            addCoin(cx, cy)
        end


        if math.random() < 0.60 then
            addEnemy(px+30, px+pw-30, py)
        end

        if math.random() < 0.25 then
            addPowerUp(px + pw*0.5, py - 60)
        end
    end
end

local nextChunkX=0
for i=1,3 do
    buildChunk(nextChunkX)
    nextChunkX=nextChunkX+CHUNK_W
end

------------------------------------------------------------
-- SALTO
------------------------------------------------------------
local function doJump()
    if state~="playing" then return end
    local canJump=player.onGround or player.coyote>0 or player.jumpsLeft>0
    if not canJump then return end
    local vx,vy=player:getLinearVelocity()
    player:setLinearVelocity(vx,JUMP_VY)
    pcall(function() audio.play(sndJump,{channel=2}) end)
    if not player.onGround and player.coyote<=0 then
        player.jumpsLeft=math.max(0,player.jumpsLeft-1)
    end
    player.onGround=false; player.coyote=0
end
btnJump:addEventListener("tap",function() doJump() end)

------------------------------------------------------------
-- TECLADO SOLO EN SIMULADOR
------------------------------------------------------------
if isSimulator then
    Runtime:addEventListener("key",function(e)
        local down=(e.phase=="down")
        if e.keyName=="left" or e.keyName=="a" then keys.left=down end
        if e.keyName=="right" or e.keyName=="d" then keys.right=down end
        if down and e.keyName=="r" then Runtime:dispatchEvent({name="restartGame"}) end
        if down and state=="playing" then
            if e.keyName=="space" or e.keyName=="up" or e.keyName=="w" then doJump() end
        end
        return false
    end)
end

------------------------------------------------------------
-- WIN / LOSE
------------------------------------------------------------
local endTxt=display.newText({parent=gUI,text="",x=CX,y=CY,width=W*0.85,font=native.systemFontBold,
    fontSize=math.max(42,math.floor(minSide*0.08)),align="center"})
endTxt.isVisible=false
local function win()
    state="win"
    endTxt.text="¡YOU WIN!\nToca REINICIAR"
    endTxt:setFillColor(0.7,1,0.85)
    endTxt.isVisible=true
    if score>maxScore then maxScore=score end
    -- meta visual
    local goal=display.newRect(gWorld,cameraX+CX+200,GROUND_Y-100,80,120)
    goal:setFillColor(0,1,0)
end
local function lose()
    state="lose"
    endTxt.text="GAME OVER\nToca REINICIAR"
    endTxt:setFillColor(1,0.78,0.85)
    endTxt.isVisible=true
end
------------------------------------------------------------
-- COLISIONES
------------------------------------------------------------
local function onCollision(e)
    if state ~= "playing" then return end
    local a,b = e.object1,e.object2
    local ply = (a.isPlayer and a) or (b.isPlayer and b)
    if not ply then return end
    local other = (ply==a) and b or a

    if e.phase=="began" then
        if other.isPlatform then
            player.groundContacts = player.groundContacts+1
            player.onGround = true
            player.jumpsLeft = player.maxJumps
            player.coyote = 0
        end
        if other.isCoin then
            removeObj(other)
            score = math.min(TARGET_SCORE, score+COIN_SCORE)
            updateHUD()
            pcall(function() audio.play(sndCollect,{channel=3}) end)
            if score>=TARGET_SCORE then win() end
        end
        if other.isPowerUp then
            removeObj(other)
            player.invul = 5.0 
        end
        if other.isEnemy then
            local vx,vy = player:getLinearVelocity()
            if vy>0 then
                removeObj(other)
                score = math.min(TARGET_SCORE, score+STOMP_SCORE)
                player:setLinearVelocity(vx,JUMP_VY*0.70)
                updateHUD()
                if score>=TARGET_SCORE then win() end
            else
                if player.invul<=0 then
                    lives = lives-1
                    player.invul = 1.2
                    score = score-HIT_PENALTY
                    updateHUD()
                    if lives<=0 then lose() end
                end
            end
        end
    elseif e.phase=="ended" then
        if other.isPlatform then
            player.groundContacts = math.max(0,player.groundContacts-1)
            if player.groundContacts==0 then
                player.onGround=false
                player.coyote=COYOTE_TIME
            end
        end
    end
end

------------------------------------------------------------
-- COLISIONES
------------------------------------------------------------
local function onCollision(e)
    if state ~= "playing" then return end
    local a,b = e.object1,e.object2
    local ply = (a.isPlayer and a) or (b.isPlayer and b)
    if not ply then return end
    local other = (ply==a) and b or a

    if e.phase=="began" then
        if other.isPlatform then
            player.groundContacts = player.groundContacts+1
            player.onGround = true
            player.jumpsLeft = player.maxJumps
            player.coyote = 0
        end
        if other.isCoin then
            removeObj(other)
            score = math.min(TARGET_SCORE, score+COIN_SCORE)
            
if score > maxScore then
    maxScore = score
end

            updateHUD()
            pcall(function() audio.play(sndCollect,{channel=3}) end)
            if score>=TARGET_SCORE then win() end
        end
        if other.isPowerUp then
            removeObj(other)
            player.invul = 5.0 
        end
        if other.isEnemy then
            local vx,vy = player:getLinearVelocity()
            if vy>0 then
                removeObj(other)
                score = math.min(TARGET_SCORE, score+STOMP_SCORE)
                player:setLinearVelocity(vx,JUMP_VY*0.70)
                updateHUD()
                if score>=TARGET_SCORE then win() end
            else
                if player.invul<=0 then
                    lives = lives-1
                    player.invul = 1.2
                    score = score-HIT_PENALTY
                    updateHUD()
                    if lives<=0 then lose() end
                end
            end
        end
    elseif e.phase=="ended" then
        if other.isPlatform then
            player.groundContacts = math.max(0,player.groundContacts-1)
            if player.groundContacts==0 then
                player.onGround=false
                player.coyote=COYOTE_TIME
            end
        end
    end
end
Runtime:addEventListener("collision", onCollision)
------------------------------------------------------------
-- LIMPIEZA + GENERACION
------------------------------------------------------------
local function cleanupBehind()
    local leftLimit = cameraX - math.floor(W*0.30)

    for i=#platforms,1,-1 do
        local p = platforms[i]
        if p and p.removeSelf and p.x and p.width then
            if (p.x + p.width*0.5) < leftLimit then
                removeObj(p)
                table.remove(platforms,i)
            end
        end
    end

    for i=#coins,1,-1 do
        local c = coins[i]
        if c and c.removeSelf and c.x then
            if c.x < leftLimit then
                removeObj(c)
                table.remove(coins,i)
            end
        end
    end

    for i=#enemies,1,-1 do
        local en = enemies[i]
        if en and en.removeSelf and en.x then
            if en.x < leftLimit then
                removeObj(en)
                table.remove(enemies,i)
            end
        end
    end
end

local function ensureAhead()
    while (nextChunkX - cameraX) < (W * 1.40) do
        buildChunk(nextChunkX)
        nextChunkX = nextChunkX + CHUNK_W
    end
end


local function restart()
    for i=#platforms,1,-1 do removeObj(platforms[i]); platforms[i]=nil end
    for i=#coins,1,-1 do removeObj(coins[i]); coins[i]=nil end
    for i=#enemies,1,-1 do removeObj(enemies[i]); enemies[i]=nil end
    platforms,coins,enemies={}, {}, {}
    score,lives,state=0,3,"playing"; endTxt.isVisible=false; timeLeft=60; updateHUD()
    player.groundContacts=0; player.onGround=false; player.jumpsLeft=player.maxJumps; player.invul=0; player.coyote=0
    player.x,player.y=160,GROUND_Y-PLAYER_H; player:setLinearVelocity(0,0)
    setCamera(0); nextChunkX=0; for i=1,3 do buildChunk(nextChunkX); nextChunkX=nextChunkX+CHUNK_W end
end
Runtime:addEventListener("restartGame",restart)

local btnR=display.newRoundedRect(gUI,CX,H-UI_MARGIN-BTN_SIZE*0.25,BTN_SIZE*2.1,BTN_SIZE*0.7,18)
btnR:setFillColor(0,0,0,0.25)
local btnRT=display.newText({parent=gUI,text="REINICIAR",x=CX,y=H-UI_MARGIN-BTN_SIZE*0.25,font=native.systemFontBold,fontSize=math.floor(HUD_SIZE*0.95)})
btnRT:setFillColor(1,1,1,0.95)
btnRT:addEventListener("tap",function() restart(); return true end)

local btnPause = display.newRoundedRect(
    gUI,
    CX,
    UI_MARGIN*4,   
    BTN_SIZE*1.2,
    BTN_SIZE*0.6,
    12
)
btnPause:setFillColor(0,0,0,0.25)

local txtPause = display.newText({
    parent=gUI,
    text="PAUSA",
    x=CX,
    y=UI_MARGIN*4,  
    font=native.systemFontBold,
    fontSize=HUD_SIZE
})
txtPause:setFillColor(1,1,1)
btnPause:addEventListener("tap", function()
    if state=="playing" then state="paused"; paused=true
    elseif state=="paused" then state="playing"; paused=false end
end)


------------------------------------------------------------
-- LOOP PRINCIPAL
------------------------------------------------------------
local lastTime=system.getTimer()
local function updateEnemies(dt)
    for i=1,#enemies do local e=enemies[i]; if e and e.removeSelf then e.x=e.x+e.dir*e.speed*dt; if e.x<e.xMin then e.x=e.xMin; e.dir=1 end; if e.x>e.xMax then e.x=e.xMax; e.dir=-1 end end end
end

Runtime:addEventListener("enterFrame",function()
    local now=system.getTimer(); local dt=(now-lastTime)/1000; lastTime=now
    if state~="playing" then return end

    timeLeft = timeLeft - dt
    if timeLeft <= 0 then lose() end


    setCamera(cameraX+scrollSpeed*dt)
    if score>0 and score%20==0 then scrollSpeed=scrollSpeed+5 end


    local vx,vy=player:getLinearVelocity(); local desiredVX=0
    local leftPressed=move.left or (isSimulator and keys.left)
    local rightPressed=move.right or (isSimulator and keys.right)
    if leftPressed then desiredVX=-MOVE_SPEED end
    if rightPressed then desiredVX=MOVE_SPEED end
    local minX=cameraX+math.floor(W*0.06); if player.x<minX then player.x=minX end
    player:setLinearVelocity(desiredVX,vy)

    if player.invul>0 then player.invul=player.invul-dt; player.alpha=(math.floor(player.invul*20)%2==0) and 0.35 or 1 else player.alpha=1 end

    if player.coyote>0 then player.coyote=math.max(0,player.coyote-dt) end

    updateEnemies(dt)

    if player.y>H+320 then
        if player.invul<=0 then lives=lives-1; player.invul=1.2; score=score-HIT_PENALTY; updateHUD(); if lives<=0 then lose() end end
        player.groundContacts=0; player.onGround=false; player.jumpsLeft=player.maxJumps; player.coyote=0
        player.x,player.y=cameraX+160,GROUND_Y-PLAYER_H; player:setLinearVelocity(0,0)
    end

    cleanupBehind(); ensureAhead()
    updateHUD()
end)
