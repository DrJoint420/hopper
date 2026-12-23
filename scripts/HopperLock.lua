-- Physical parking lock, adapted from the crusher's server-owned fixed feet.
HopperLock={}
local H=HopperLock
H.modName=g_currentModName or "FS25_Hopper200K"
function H.prerequisitesPresent(s) return true end
function H.initSpecialization()
 Vehicle.xmlSchemaSavegame:register(XMLValueType.BOOL,"vehicles.vehicle(?)."..H.modName..".hopperLock#locked","Hopper parking lock",false)
end
function H.registerEventListeners(t)
 for _,n in ipairs({"onPreLoad","onLoad","onLoadFinished","onRegisterActionEvents","onReadStream","onWriteStream"}) do SpecializationUtil.registerEventListener(t,n,H) end
end
function H.registerOverwrittenFunctions(t)
 SpecializationUtil.registerOverwrittenFunction(t,"getIsInputAttacherActive",H.getIsInputAttacherActive)
end
function H.onPreLoad(self)
 local mn=g_currentMission and g_currentMission.interactiveControl and g_currentMission.interactiveControl.modName or "FS25_interactiveControl"
 local env=_G[mn];local f=env and env.InteractiveFunctions
 if not f or H.registered then return end
 local ready=function(v) return v.hopperLock~=nil and not v:getIsInShowroom() end
 f.addFunction("HOPPER_LOCK",{
  posFunc=function(v,d,noEvent) if not noEvent and ready(v) then H.request(v,false) end end,
  negFunc=function(v,d,noEvent) if not noEvent and ready(v) then H.request(v,true) end end,
  updateFunc=function(v) return v.hopperLock~=nil and not v.hopperLock.locked end,isBlockedFunc=ready})
 H.registered=true
end
function H.onLoad(self,savegame)
 self.hopperLock={locked=false,events={},fixedCollisions={},footSamples={}}
 local state=self.hopperLock
 state.modelScale=(self.xmlFile:getValue("vehicle.base.size#width",10.2))/10.2
 local function collect(n)
  local name=getName(n)
  local foot=n==self.rootNode or name:match("^footCollision")
  local permanent=foot or name:match("^postCollision") or name:match("^wallCollision") or name=="controlPanelCollision" or name:match("^braceCollision") or name:match("^midBeamCollision") or name=="hydraulicAssemblyCollision"
  if permanent then
   table.insert(state.fixedCollisions,{node=n,group=getCollisionFilterGroup(n),mask=getCollisionFilterMask(n),child=n~=self.rootNode})
  end
  for i=0,getNumOfChildren(n)-1 do collect(getChildAt(n,i)) end
 end
 collect(self.rootNode)
 -- Four 1 m foot plates, measured from the exported collision meshes.
 -- Store their bottom corners in root space: mesh-reading APIs are editor-only.
 for _,cx in ipairs({-4.53,4.53}) do
  for _,cz in ipairs({-4.53,4.53}) do
   for _,dx in ipairs({-.5,.5}) do for _,dz in ipairs({-.5,.5}) do
    table.insert(state.footSamples,{node=self.rootNode,x=(cx+dx)*state.modelScale,y=0,z=(cz+dz)*state.modelScale})
   end end
  end
 end
 if savegame and not savegame.resetVehicles then self.hopperLock.locked=savegame.xmlFile:getValue(savegame.key.."."..H.modName..".hopperLock#locked",false) end
end
function H.onLoadFinished(self) H.apply(self,self.hopperLock.locked) end
function H.saveToXMLFile(self,xmlFile,key) xmlFile:setValue(key.."#locked",self.hopperLock.locked) end
function H.getIsInputAttacherActive(self,superFunc,...)
 if self.hopperLock and self.hopperLock.locked then return false end
 return superFunc(self,...)
end
-- Only lift penetrating feet at unlock; never snap a raised or trailer-carried hopper down.
function H.clearTerrainContact(self)
 if not g_terrainNode or self:getAttacherVehicle()~=nil then return end
 local lift=0
 for _,p in ipairs(self.hopperLock.footSamples) do
  local x,y,z=localToWorld(p.node,p.x,p.y,p.z)
  local ground=getTerrainHeightAtWorldPos(g_terrainNode,x,y,z)
  lift=math.max(lift,ground+.025-y)
 end
 if lift>0 then
  local x,y,z=getWorldTranslation(self.rootNode)
  setWorldTranslation(self.rootNode,x,y+lift,z)
 end
end
function H.apply(self,locked)
 self.hopperLock.locked=locked
 if not self.isServer or self:getIsInShowroom() then return end
 local c=self.components[1];local dynamic=not locked
 if (c.isDynamic==true)==dynamic and (c.isKinematic==true)==locked then return end
 local mass=c.mass or c.defaultMass
 if c.isDynamic then setLinearVelocity(self.rootNode,0,0,0);setAngularVelocity(self.rootNode,0,0,0) end
 local added=self.isAddedToPhysics==true
 if added then self:removeFromPhysics() end
 setRigidBodyType(self.rootNode,locked and RigidBodyType.KINEMATIC or RigidBodyType.DYNAMIC)
 c.isDynamic=dynamic;c.isKinematic=locked;c.isStatic=false
 for _,col in ipairs(self.hopperLock.fixedCollisions) do
  if col.child then setIsCompoundChild(col.node,true) end
  setCollisionFilterGroup(col.node,col.group);setCollisionFilterMask(col.node,col.mask)
 end
 if HopperTransport and HopperTransport.restoreCollisions then HopperTransport.restoreCollisions(self) end
 if dynamic then
  H.clearTerrainContact(self)
  if mass and mass>0 then setMass(self.rootNode,mass) end
  local sy=self.hopperLock.modelScale or 1
  setCenterOfMass(self.rootNode,0,2*sy,0)
  setSolverIterationCount(self.rootNode,c.solverIterationCount or 40)
 end
 if added then self:addToPhysics() end
 c.lastMass=-1;self:setMassDirty()
 if dynamic and added then
  self:updateMass()
  setLinearVelocity(self.rootNode,0,0,0);setAngularVelocity(self.rootNode,0,0,0)
 end
 self:raiseActive()
end
function H.request(self,locked)
 if not self.isServer then g_client:getServerConnection():sendEvent(HopperLockEvent.new(self,locked));return end
 H.execute(self,locked)
end
function H.execute(self,locked)
 if not self.hopperLock or self:getIsInShowroom() or self.hopperLock.locked==locked then return end
 if locked then
  if self:getAttacherVehicle()~=nil then return end
  local env=_G.FS25_0_THBetterWinch;local m=g_thBetterWinch or (env and env.g_thBetterWinch)
  local obj=m and m.attachableObjects and m.attachableObjects.byTarget and m.attachableObjects.byTarget[self]
  if obj and obj.attachedComponentsArray and next(obj.attachedComponentsArray) then return end
 end
 H.apply(self,locked)
 self:playAnimation(locked and "panelLockPress" or "panelUnlockPress",1,0,true)
 if g_server then g_server:broadcastEvent(HopperLockEvent.new(self,locked),nil,nil,self) end
end
function H.onRegisterActionEvents(self,active,ignore)
 if not self.isClient then return end
 local s=self.hopperLock;self:clearActionEventsTable(s.events)
 if ignore then
  local _,id=self:addActionEvent(s.events,InputAction.HOPPER_LOCK,self,H.actionEvent,false,true,false,true)
  g_inputBinding:setActionEventText(id,g_i18n:getText("input_HOPPER_LOCK"))
 end
end
function H.actionEvent(self) H.request(self,not self.hopperLock.locked) end
function H.onWriteStream(self,id,c) streamWriteBool(id,self.hopperLock.locked) end
function H.onReadStream(self,id,c) H.apply(self,streamReadBool(id)) end
HopperLockEvent={};local mt=Class(HopperLockEvent,Event);InitEventClass(HopperLockEvent,"HopperLockEvent")
function HopperLockEvent.emptyNew() return Event.new(mt) end
function HopperLockEvent.new(v,locked) local e=HopperLockEvent.emptyNew();e.vehicle=v;e.locked=locked;return e end
function HopperLockEvent:writeStream(id,c) NetworkUtil.writeNodeObject(id,self.vehicle);streamWriteBool(id,self.locked) end
function HopperLockEvent:readStream(id,c) self.vehicle=NetworkUtil.readNodeObject(id);self.locked=streamReadBool(id);self:run(c) end
function HopperLockEvent:run(c)
 local v=self.vehicle;if not v or not v.hopperLock then return end
 if c:getIsServer() then H.apply(v,self.locked)
 elseif v.isServer then
  local m=g_currentMission;local p=m and m.playerSystem and m.playerSystem:getPlayerByConnection(c)
  if p and m.accessHandler and m.accessHandler:canFarmAccess(p.farmId,v) then H.execute(v,self.locked) end
 end
end
