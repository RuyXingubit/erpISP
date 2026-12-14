package com.erpisp.customers.internal;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.*;

import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;

@RestController
@RequestMapping("/api/customers")
public class CustomerController {

    private final CustomerService customerService;

    public CustomerController(CustomerService customerService) {
        this.customerService = customerService;
    }

    public record AddressPayload(
            String label,
            @NotBlank String street,
            @NotBlank String number,
            @NotBlank String neighborhood,
            @NotBlank String city,
            @NotBlank @Size(min = 2, max = 2) String state,
            String zipCode,
            String reference,
            BigDecimal latitude,
            BigDecimal longitude
    ) {
        CustomerService.AddressInput toInput() {
            return new CustomerService.AddressInput(
                    label, street, number, neighborhood, city, state, zipCode, reference, latitude, longitude
            );
        }
    }

    public record CreateCustomerRequest(
            @NotBlank String personType,
            @NotBlank String document,
            @NotBlank String name,
            String phone,
            String email,
            @Valid AddressPayload initialAddress
    ) {}

    public record UpdateCustomerRequest(
            @NotBlank String name,
            String phone,
            String email,
            boolean active
    ) {}

    public record UpdateCoordinatesRequest(
            BigDecimal latitude,
            BigDecimal longitude,
            String reference
    ) {}

    @GetMapping
    public List<CustomerService.CustomerView> list(@RequestParam(required = false) String q) {
        return customerService.listCustomers(q);
    }

    @GetMapping("/{id}")
    public CustomerService.CustomerView getById(@PathVariable UUID id) {
        return customerService.getById(id);
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public CustomerService.CustomerView create(@Valid @RequestBody CreateCustomerRequest request) {
        return customerService.createCustomer(
                request.personType(),
                request.document(),
                request.name(),
                request.phone(),
                request.email(),
                request.initialAddress() != null ? request.initialAddress().toInput() : null
        );
    }

    @PutMapping("/{id}")
    public CustomerService.CustomerView update(@PathVariable UUID id,
                                               @Valid @RequestBody UpdateCustomerRequest request) {
        return customerService.updateCustomer(id, request.name(), request.phone(), request.email(), request.active());
    }

    @PostMapping("/{id}/addresses")
    @ResponseStatus(HttpStatus.CREATED)
    public CustomerService.AddressView addAddress(@PathVariable UUID id,
                                                  @Valid @RequestBody AddressPayload request) {
        return customerService.addAddress(id, request.toInput());
    }

    @PutMapping("/{customerId}/addresses/{addressId}")
    public CustomerService.AddressView updateAddress(@PathVariable UUID customerId,
                                                     @PathVariable UUID addressId,
                                                     @Valid @RequestBody AddressPayload request) {
        return customerService.updateAddress(customerId, addressId, request.toInput());
    }

    @PatchMapping("/{customerId}/addresses/{addressId}/coordinates")
    public CustomerService.AddressView updateCoordinates(@PathVariable UUID customerId,
                                                         @PathVariable UUID addressId,
                                                         @RequestBody UpdateCoordinatesRequest request) {
        return customerService.updateCoordinates(
                customerId,
                addressId,
                request.latitude(),
                request.longitude(),
                request.reference()
        );
    }
}
