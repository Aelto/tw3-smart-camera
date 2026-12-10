@wrapMethod(CR4PlayerStateHorseRiding)
function OnGameCameraPostTick(
  out moveData: SCameraMovementData,
  dt: float
) {
  if (
    parent.smart_camera_processor &&
    parent.smart_camera_processor.horseCameraPostTick(
      (W3HorseComponent)vehicle,
      moveData,
      dt
    )
  ) {
    return true;
  }

  return wrappedMethod(moveData, dt);
}

@wrapMethod(CR4PlayerStateHorseRiding)
function OnGameCameraTick(
  out moveData: SCameraMovementData,
  dt: float
) {
  if (
    !parent.smart_camera_data.settings.is_enabled_on_horse ||
    parent.vehicleCbtMgrAiming ||
    parent.playerAiming.GetCurrentStateName() == 'Aiming'
  ) {
    return wrappedMethod(moveData, dt);
  }

  return true;
}
