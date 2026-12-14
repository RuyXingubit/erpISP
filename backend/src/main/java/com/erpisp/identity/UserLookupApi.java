package com.erpisp.identity;

import com.erpisp.shared.Department;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

public interface UserLookupApi {

    record OperatorInfo(
            UUID id,
            String fullName,
            String email,
            UserRole role,
            List<Department> departments
    ) {}

    Optional<OperatorInfo> findActiveOperator(UUID id);

    List<OperatorInfo> listActiveOperators();
}
