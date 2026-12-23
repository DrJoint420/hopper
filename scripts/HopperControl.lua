-- Storage hopper with native FS25 conveyor discharge and strict single-product storage.
HopperControl = {}

function HopperControl.prerequisitesPresent(specializations)
    return SpecializationUtil.hasSpecialization(ConveyorBelt, specializations)
       and SpecializationUtil.hasSpecialization(Motorized, specializations)
       and SpecializationUtil.hasSpecialization(AnimatedVehicle, specializations)
end

function HopperControl.registerEventListeners(vehicleType)
    SpecializationUtil.registerEventListener(vehicleType, "onLoadFinished", HopperControl)
    SpecializationUtil.registerEventListener(vehicleType, "onUpdateTick", HopperControl)
    SpecializationUtil.registerEventListener(vehicleType, "onStopMotor", HopperControl)
end

function HopperControl.registerOverwrittenFunctions(vehicleType)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getFillUnitAllowsFillType", HopperControl.getFillUnitAllowsFillType)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getFillUnitFreeCapacity", HopperControl.getFillUnitFreeCapacity)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getDischargeNodeEmptyFactor", HopperControl.getDischargeNodeEmptyFactor)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getIsDischargeNodeActive", HopperControl.getIsDischargeNodeActive)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getCanDischargeToObject", HopperControl.getCanDischargeToObject)
    SpecializationUtil.registerOverwrittenFunction(vehicleType, "getStopMotorOnLeave", HopperControl.getStopMotorOnLeave)
end

function HopperControl:onLoadFinished()
    -- A hopper is a buffer, unlike a conveyor's short moving belt.
    self.spec_fillUnit.fillTypeChangeThreshold = 0
    self.spec_motorized.stopMotorOnLeave = false
    self.hopperGateTargetOpen = false
end

function HopperControl:getFillUnitAllowsFillType(superFunc, fillUnitIndex, fillType)
    if fillUnitIndex == 1 then
        if self:getFillUnitFillLevel(1) > 0 and self:getFillUnitFillType(1) ~= fillType then
            return false
        end
        -- Do not inherit the conveyor's downstream trailer type restriction.
        return FillUnit.getFillUnitAllowsFillType(self, fillUnitIndex, fillType)
    end
    return superFunc(self, fillUnitIndex, fillType)
end

function HopperControl:getFillUnitFreeCapacity(superFunc, fillUnitIndex, fillTypeIndex, farmId)
    if fillUnitIndex == 1 then
        -- Do not add the receiving trailer's free capacity to our 200,000 L.
        return FillUnit.getFillUnitFreeCapacity(self, fillUnitIndex, fillTypeIndex, farmId)
    end
    return superFunc(self, fillUnitIndex, fillTypeIndex, farmId)
end

function HopperControl:getStopMotorOnLeave(superFunc)
    return false
end

function HopperControl:getDischargeNodeEmptyFactor(superFunc, dischargeNode)
    if dischargeNode.fillUnitIndex == 1 then
        -- Keep both material transfer and its effect off until the gate has
        -- completed its travel. Target detection deliberately stays independent.
        local time = self:getAnimationTime("hydraulicGate")
        return self:getIsMotorStarted() and self.hopperGateTargetOpen == true
            and time ~= nil and time >= 0.999999 and 1 or 0
    end
    return superFunc(self, dischargeNode)
end

function HopperControl:getIsDischargeNodeActive(superFunc, dischargeNode)
    return self:getIsMotorStarted() and superFunc(self, dischargeNode)
end

function HopperControl:getCanDischargeToObject(superFunc, dischargeNode)
    return self:getIsMotorStarted() and superFunc(self, dischargeNode)
end

function HopperControl:onUpdateTick(dt)
    if self.isServer then
        local node = self.spec_dischargeable.currentDischargeNode
        local shouldOpen = self:getIsMotorStarted() and node ~= nil
            and self:getFillUnitFillLevel(1) > 0
            and self:getCanDischargeToObject(node)
        if shouldOpen ~= self.hopperGateTargetOpen then
            self.hopperGateTargetOpen = shouldOpen
            self:playAnimation("hydraulicGate", shouldOpen and 1 or -1,
                self:getAnimationTime("hydraulicGate"), false)
        end
        -- Keep detecting incoming trailers even while the player drives another vehicle.
        if self:getIsMotorStarted() or self:getIsAnimationPlaying("hydraulicGate") then
            self:raiseActive()
        end
    end
end

function HopperControl:onStopMotor()
    if self.isServer and self.spec_dischargeable.currentDischargeNode ~= nil then
        self:setDischargeState(Dischargeable.DISCHARGE_STATE_OFF)
    end
    if self.isServer and self.hopperGateTargetOpen then
        self.hopperGateTargetOpen = false
        self:playAnimation("hydraulicGate", -1, self:getAnimationTime("hydraulicGate"), false)
    end
end
