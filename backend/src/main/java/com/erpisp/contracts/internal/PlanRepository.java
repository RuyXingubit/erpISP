package com.erpisp.contracts.internal;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface PlanRepository extends JpaRepository<Plan, UUID> {
    boolean existsByCodeIgnoreCase(String code);
    Optional<Plan> findByBlockProfileTrue();
    List<Plan> findAllByOrderByBlockProfileAscMonthlyPriceAsc();
}
