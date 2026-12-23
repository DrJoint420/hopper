-- Commandes du boitier accessibles a pied sans grand volume physique.
HopperPanelProximity={}
local H=HopperPanelProximity
function H.prerequisitesPresent(s) return true end
function H.registerEventListeners(t)
 SpecializationUtil.registerEventListener(t,"onLoadFinished",H)
 SpecializationUtil.registerEventListener(t,"onDelete",H)
end
function H.onLoadFinished(self)
 if not self.isClient or self:getIsInShowroom() then return end
 local node=I3DUtil.indexToObject(self.components,"panelInteractionArea",self.i3dMappings)
 if node==nil then return end
 local watcher={vehicle=self,node=node,elapsed=200,inside=false,mission=g_currentMission}
 watcher.update=H.update
 self.hopperPanelProximity=watcher
 watcher.mission:addUpdateable(watcher)
end
function H.update(w,dt)
 w.elapsed=w.elapsed+dt
 if w.elapsed<200 then return end
 w.elapsed=0
 local v=w.vehicle;local spec=v.spec_interactiveControl
 if spec==nil or v.interactiveControlTriggerCallback==nil then return end
 local player=g_localPlayer
 local inside=false
 if player~=nil and player.rootNode~=nil and entityExists(player.rootNode) then
  local x,y,z=getWorldTranslation(player.rootNode)
  -- Test autour du torse du joueur, dans l'ancien volume de commande.
  x,y,z=worldToLocal(w.node,x,y+0.9,z)
  inside=math.abs(x)<=1.25 and math.abs(y)<=1.5 and math.abs(z-1)<=1.5
  if inside~=w.inside or (inside and not spec.isPlayerInRange) then
   -- Le callback natif IC conserve ses controles de ferme et de preferences.
   v:interactiveControlTriggerCallback(nil,player.rootNode,inside,not inside,false)
  end
 elseif w.inside and spec.isPlayerInRange then
  spec.isPlayerInRange=false
  if w.mission.interactiveControl then w.mission.interactiveControl:setPlayerInRange(false) end
 end
 w.inside=inside
 if inside and spec.isPlayerInRange then v:raiseActive() end
end
function H.onDelete(self)
 local w=self.hopperPanelProximity
 if w==nil then return end
 w.mission:removeUpdateable(w)
 if w.inside and self.spec_interactiveControl and self.spec_interactiveControl.isPlayerInRange then
  self.spec_interactiveControl.isPlayerInRange=false
  if w.mission.interactiveControl then w.mission.interactiveControl:setPlayerInRange(false) end
 end
 self.hopperPanelProximity=nil
end
