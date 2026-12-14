package com.erpisp.contracts;

import java.util.List;
import java.util.UUID;

public record PlanRadiusSyncedEvent(
        UUID planId,
        String groupCode,
        boolean blockProfile,
        List<RadiusAttributeSpec> attributes
) {}
