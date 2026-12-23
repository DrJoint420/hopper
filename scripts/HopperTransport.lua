-- Grey crusher panel adapted to the hopper; transport state is server-authoritative.
HopperTransport = {}
local H=HopperTransport
H.modName=g_currentModName or "FS25_Hopper200K"
function H.prerequisitesPresent(s) return SpecializationUtil.hasSpecialization(Motorized,s) end
function H.initSpecialization()
 Vehicle.xmlSchemaSavegame:register(XMLValueType.BOOL,"vehicles.vehicle(?)."..H.modName..".hopperTransport#enabled","Transport frame fitted",false)
end
function H.registerEventListeners(t)
 for _,n in ipairs({"onPreLoad","onLoad","onUpdate","onRegisterActionEvents","onReadStream","onWriteStream"}) do SpecializationUtil.registerEventListener(t,n,H) end
end
function H.registerOverwrittenFunctions(t)
 SpecializationUtil.registerOverwrittenFunction(t,"getCanMotorRun",H.getCanMotorRun)
 SpecializationUtil.registerOverwrittenFunction(t,"getIsInputAttacherActive",H.getIsInputAttacherActive)
end
function H.onPreLoad(self)
 local mn=g_currentMission and g_currentMission.interactiveControl and g_currentMission.interactiveControl.modName or "FS25_interactiveControl"
 local env=_G[mn];local f=env and env.InteractiveFunctions
 if f==nil or H.icRegistered then return end
 local ready=function(v) return v.hopperTransport~=nil and not v:getIsInShowroom() end
 local set=function(v,action,noEventSend) if not noEventSend and ready(v) then H.request(v,action) end end
 f.addFunction("HOPPER_ENGINE",{posFunc=function(v,d,n) set(v,1,n) end,negFunc=function(v,d,n) set(v,2,n) end,updateFunc=function(v) return v:getIsMotorStarted() end,isBlockedFunc=ready})
 f.addFunction("HOPPER_STOP",{posFunc=function(v,d,n) set(v,2,n) end,negFunc=function(v,d,n) set(v,2,n) end,isBlockedFunc=ready})
 f.addFunction("HOPPER_TRANSPORT",{posFunc=function(v,d,n) set(v,4,n) end,negFunc=function(v,d,n) set(v,5,n) end,updateFunc=function(v) local s=v.hopperTransport;return s~=nil and (s.enabled or s.pending) end,isBlockedFunc=ready})
 H.icRegistered=true
end
local function mapped(self,name) return I3DUtil.indexToObject(self.components,name,self.i3dMappings) end
-- Better Winch exige des Shape pour tous les composants enregistres.
-- Les anneaux sont sur le composant 1 ; le composant 2 des poutres est un TG.
-- Presenter seulement le composant 1 pendant la lecture synchrone du treuil.
-- Aucune modification des nodes, joints ou collisions physiques.
function H.installWinchCompatibility()
 local env=_G.FS25_0_THBetterWinch
 local cls=env and env.THBetterWinchAttachable
 if not cls or not cls.load or cls.hopper200KCompatibility then return end
 local original=cls.load
 cls.load=function(objectData,...)
  local vehicle=objectData.target
  if not vehicle or not vehicle.hopperTransport then return original(objectData,...) end
  local components=vehicle.components
  if not components or not components[1] then return original(objectData,...) end
  vehicle.components={components[1]}
  local ok,result=pcall(original,objectData,...)
  vehicle.components=components
  if not ok then error(result,0) end
  return result
 end
 cls.hopper200KCompatibility=true
end
function H.onLoad(self,savegame)
 local s={enabled=false,pending=false,events={},collisions={},hooks={}}
 self.hopperTransport=s;H.installWinchCompatibility();s.frame=mapped(self,"transportFrame")
 s.collisionTypes={}
 assert(#self.components==1,"Hopper requires one physical component")
 for i=0,7 do
  local n=mapped(self,"transportCollision"..i)
  assert(n~=nil,"Missing transport collision "..i)
  s.collisions[i+1]=n
  s.collisionTypes[i+1]=getRigidBodyType(n)
 end
 for i=0,3 do s.hooks[i+1]=mapped(self,"towHook"..i) end
 -- A new purchase arrives with its transport beams fitted. Saved vehicles keep their mode.
 local enabled=true
 if savegame~=nil and not savegame.resetVehicles then enabled=savegame.xmlFile:getValue(savegame.key.."."..H.modName..".hopperTransport#enabled",false) end
 H.apply(self,enabled)
end
function H.saveToXMLFile(self,xmlFile,key) xmlFile:setValue(key.."#enabled",self.hopperTransport.enabled) end
-- Meme sequence que CrusherTransport : retirer du compound ET passer a NONE.
-- Appeler uniquement lorsque le vehicule est hors simulation.
function H.restoreCollisions(self)
 local s=self.hopperTransport;if not s then return end
 for i,n in ipairs(s.collisions) do
  setIsCompoundChild(n,s.enabled)
  setRigidBodyType(n,s.enabled and s.collisionTypes[i] or RigidBodyType.NONE)
  setCollisionFilterGroup(n,s.enabled and 65540 or 0)
  setCollisionFilterMask(n,s.enabled and 4265606019 or 0)
 end
end
function H.apply(self,enabled)
 local s=self.hopperTransport
 s.enabled=enabled;s.pending=false
 if s.frame~=nil then setVisibility(s.frame,enabled) end
 for _,n in ipairs(s.hooks) do setVisibility(n,enabled) end
 if s.physicsEnabled~=enabled then
  local added=self.isAddedToPhysics==true
  if added then self:removeFromPhysics() end
  H.restoreCollisions(self)
  if added then
   self:addToPhysics()
   if self.isServer then
    for _,component in ipairs(self.components) do component.lastMass=-1 end
    self:setMassDirty()
   end
  end
  s.physicsEnabled=enabled
 end
 self:raiseActive()
end
function H.getCanMotorRun(self,superFunc,...)
 local s=self.hopperTransport;if s and (s.enabled or s.pending) then return false end
 return superFunc(self,...)
end
function H.getIsInputAttacherActive(self,superFunc,joint,...)
 local s=self.hopperTransport;if not s or not s.enabled then return false end
 return superFunc(self,joint,...)
end
function H.request(self,action)
 if not self.isServer then g_client:getServerConnection():sendEvent(HopperPanelEvent.new(self,action));return end
 H.execute(self,action)
end
function H.execute(self,action)
 local s=self.hopperTransport;if not s or self:getIsInShowroom() then return end
 if action==1 then
  if self:getCanMotorRun() and not self:getIsMotorStarted() then self:startMotor();self:playAnimation("panelStartPress",1,0,true);self:raiseActive() end
 elseif action==2 then
  self:stopMotor();self:playAnimation("panelStopPress",1,0,true)
 elseif action==0 or action==4 or action==5 then
  local target=action==4 or (action==0 and not (s.enabled or s.pending))
  if target then
   if s.enabled or s.pending then return end
   s.pending=true;self:stopMotor()
   self:playAnimation("hydraulicGate",-1,self:getAnimationTime("hydraulicGate"),false)
   self:raiseActive()
  else
   -- Keep the transport frame fitted while held by the Volvo tool or a winch.
   if self:getAttacherVehicle()~=nil then return end
   local env=_G.FS25_0_THBetterWinch;local manager=g_thBetterWinch or (env and env.g_thBetterWinch)
   local objects=manager and manager.attachableObjects and manager.attachableObjects.byTarget
   local obj=objects and objects[self]
   if obj and obj.attachedComponentsArray and next(obj.attachedComponentsArray)~=nil then return end
   H.apply(self,false);HopperPanelEvent.sendState(self,false)
  end
 end
end
function H.onUpdate(self,dt)
 local s=self.hopperTransport
 if self.isServer and s and s.pending then
  if (self:getAnimationTime("hydraulicGate") or 0)<=.000001 then H.apply(self,true);HopperPanelEvent.sendState(self,true) else self:raiseActive() end
 end
end
function H.onRegisterActionEvents(self,isActiveForInput,isActiveForInputIgnoreSelection)
 if self.isClient then
  local s=self.hopperTransport;self:clearActionEventsTable(s.events)
  if isActiveForInputIgnoreSelection then
   local _,id=self:addActionEvent(s.events,InputAction.HOPPER_TRANSPORT,self,H.actionEvent,false,true,false,true)
   g_inputBinding:setActionEventText(id,g_i18n:getText("input_HOPPER_TRANSPORT"))
  end
 end
end
function H.actionEvent(self) H.request(self,0) end
function H.onWriteStream(self,streamId,connection) streamWriteBool(streamId,self.hopperTransport.enabled) end
function H.onReadStream(self,streamId,connection) H.apply(self,streamReadBool(streamId)) end
HopperPanelEvent={};local HopperPanelEvent_mt=Class(HopperPanelEvent,Event);InitEventClass(HopperPanelEvent,"HopperPanelEvent")
function HopperPanelEvent.emptyNew() return Event.new(HopperPanelEvent_mt) end
function HopperPanelEvent.new(vehicle,action) local e=HopperPanelEvent.emptyNew();e.vehicle=vehicle;e.action=action;return e end
function HopperPanelEvent:writeStream(id,c) NetworkUtil.writeNodeObject(id,self.vehicle);streamWriteUIntN(id,self.action,3) end
function HopperPanelEvent:readStream(id,c) self.vehicle=NetworkUtil.readNodeObject(id);self.action=streamReadUIntN(id,3);self:run(c) end
function HopperPanelEvent:run(c)
 if not self.vehicle or not self.vehicle.hopperTransport then return end
 if c:getIsServer() then
  if self.action==6 or self.action==7 then H.apply(self.vehicle,self.action==7) end
 elseif self.vehicle.isServer and self.action<=5 then
  local mission=g_currentMission;local system=mission and mission.playerSystem;local player=system and system:getPlayerByConnection(c)
  if player and mission.accessHandler and mission.accessHandler:canFarmAccess(player.farmId,self.vehicle) then H.execute(self.vehicle,self.action) end
 end
end
function HopperPanelEvent.sendState(vehicle,enabled) if g_server~=nil then g_server:broadcastEvent(HopperPanelEvent.new(vehicle,enabled and 7 or 6),nil,nil,vehicle) end end
