function SC_applyClueInteractionOffset(
  out rotation: EulerAngles,
  out position_offset: Vector,
  player: CR4Player
) {
  var rotation_to_target: EulerAngles;

  rotation_to_target = VecToRotation(
    player.GetWorldPosition() - theCamera.GetCameraPosition()
  );
  rotation.Yaw = LerpAngleF(
    0.8,
    rotation.Yaw,
    rotation_to_target.Yaw
  );

  rotation.Pitch = LerpAngleF(
    0.5,
    rotation.Pitch,
    -rotation_to_target.Pitch
  );

  position_offset.X += 0.2;
  position_offset.Y += 1;
  position_offset.Z += -1;
}

function SC_getUpdatedRotationToLookAtTarget(
  rotation: EulerAngles,
  player: CR4Player,
  delta: float,
  player_speed: float
): EulerAngles {
  var interaction_target: CInteractionComponent;
  var interaction_entity: CGameplayEntity;
  var rotation_to_target: EulerAngles;
  var target_position: Vector;

  interaction_target = theGame
    .GetInteractionsManager()
    .GetActiveInteraction();
  if (!interaction_target) {
    SC_updateCursor(
      delta * 2,
      player.smart_camera_data.interaction_focus_cursor,
      false
    );

    return rotation;
  }

  SC_updateCursor(
    delta,
    player.smart_camera_data.interaction_focus_cursor,
    true
  );

  if (player.smart_camera_data.interaction_focus_cursor > 0) {
    interaction_entity = (CGameplayEntity)interaction_target.GetEntity();

    target_position = interaction_entity.GetWorldPosition();
    rotation_to_target = VecToRotation(
      target_position - theCamera.GetCameraPosition()
    );

    rotation.Yaw = LerpAngleF(
      0.30 / (1 + player_speed) * MaxF(
        player.smart_camera_data.interaction_focus_cursor,
        0
      ),
      rotation.Yaw,
      rotation_to_target.Yaw
    );

    rotation.Pitch = LerpAngleF(
      0.30 / (1 + player_speed) * MaxF(
        player.smart_camera_data.interaction_focus_cursor,
        0
      ),
      rotation.Pitch,
      -rotation_to_target.Pitch
    );
  }

  return rotation;
}

function SC_shouldDisableExplorationPosTick(
  player: CR4Player
): bool {
  return player.smart_camera_data.settings.is_enabled_in_combat && !player.IsCameraLockedToTarget();
}
