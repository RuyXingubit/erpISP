package com.erpisp.shared;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;

@Component
public class ProviderClock {

    private final ZoneId zoneId;

    public ProviderClock(@Value("${erp.lifecycle.timezone:America/Sao_Paulo}") String timezone) {
        this.zoneId = ZoneId.of(timezone);
    }

    public ZoneId zone() {
        return zoneId;
    }

    public LocalDate today() {
        return LocalDate.now(zoneId);
    }

    public LocalDate toLocalDate(Instant instant) {
        return (instant != null ? instant : Instant.now()).atZone(zoneId).toLocalDate();
    }
}
