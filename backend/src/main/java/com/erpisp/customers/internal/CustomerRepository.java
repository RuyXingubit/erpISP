package com.erpisp.customers.internal;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.UUID;

public interface CustomerRepository extends JpaRepository<Customer, UUID> {

    boolean existsByDocument(String document);

    List<Customer> findAllByOrderByCreatedAtDesc();

    @Query("""
            SELECT c FROM Customer c
            WHERE LOWER(c.name) LIKE LOWER(CONCAT('%', :q, '%'))
               OR c.document LIKE CONCAT('%', :digits, '%')
            ORDER BY c.createdAt DESC
            """)
    List<Customer> search(@Param("q") String q, @Param("digits") String digits);
}
