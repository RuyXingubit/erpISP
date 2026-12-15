package com.erpisp.billing.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface PaymentGatewayConfigRepository extends JpaRepository<PaymentGatewayConfig, String> {

    Optional<PaymentGatewayConfig> findByGatewayCodeIgnoreCase(String gatewayCode);

    Optional<PaymentGatewayConfig> findFirstByEnabledTrueAndDefaultGatewayTrue();

    List<PaymentGatewayConfig> findAllByOrderByGatewayCodeAsc();
}
