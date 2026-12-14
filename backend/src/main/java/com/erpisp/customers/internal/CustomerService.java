package com.erpisp.customers.internal;

import com.erpisp.customers.CustomerLookupApi;
import com.erpisp.shared.AuditService;
import com.erpisp.shared.BusinessException;
import com.erpisp.shared.ResourceNotFoundException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.*;
import java.util.stream.Collectors;

@Service
public class CustomerService implements CustomerLookupApi {

    private final CustomerRepository customerRepository;
    private final CustomerAddressRepository addressRepository;
    private final AuditService auditService;

    public CustomerService(CustomerRepository customerRepository,
                           CustomerAddressRepository addressRepository,
                           AuditService auditService) {
        this.customerRepository = customerRepository;
        this.addressRepository = addressRepository;
        this.auditService = auditService;
    }

    public record AddressView(
            UUID id,
            String label,
            String street,
            String number,
            String neighborhood,
            String city,
            String state,
            String zipCode,
            String reference,
            BigDecimal latitude,
            BigDecimal longitude
    ) {}

    public record CustomerView(
            UUID id,
            String personType,
            String document,
            String name,
            String phone,
            String email,
            boolean active,
            Instant createdAt,
            List<AddressView> addresses
    ) {}

    public record AddressInput(
            String label,
            String street,
            String number,
            String neighborhood,
            String city,
            String state,
            String zipCode,
            String reference,
            BigDecimal latitude,
            BigDecimal longitude
    ) {}

    @Transactional(readOnly = true)
    public List<CustomerView> listCustomers(String query) {
        List<Customer> customers;
        if (query == null || query.isBlank()) {
            customers = customerRepository.findAllByOrderByCreatedAtDesc();
        } else {
            String trimmed = query.trim();
            String digits = trimmed.replaceAll("\\D", "");
            if (digits.isEmpty()) {
                digits = "__NO_MATCH__";
            }
            customers = customerRepository.search(trimmed, digits);
        }
        if (customers.isEmpty()) {
            return List.of();
        }
        List<UUID> ids = customers.stream().map(Customer::getId).toList();
        Map<UUID, List<AddressView>> addressesByCustomer = addressRepository.findByCustomerIdInOrderByCreatedAtAsc(ids)
                .stream()
                .collect(Collectors.groupingBy(
                        CustomerAddress::getCustomerId,
                        Collectors.mapping(CustomerService::toAddressView, Collectors.toList())
                ));

        return customers.stream()
                .map(c -> toCustomerView(c, addressesByCustomer.getOrDefault(c.getId(), List.of())))
                .toList();
    }

    @Transactional(readOnly = true)
    public CustomerView getById(UUID customerId) {
        Customer customer = customerRepository.findById(customerId)
                .orElseThrow(() -> new ResourceNotFoundException("Cliente não encontrado."));
        List<AddressView> addresses = addressRepository.findByCustomerIdOrderByCreatedAtAsc(customerId)
                .stream()
                .map(CustomerService::toAddressView)
                .toList();
        return toCustomerView(customer, addresses);
    }

    @Transactional
    public CustomerView createCustomer(String personType, String rawDocument, String name,
                                       String phone, String email, AddressInput initialAddress) {
        String normalizedType = normalizePersonType(personType);
        String cleanDoc = validateAndNormalizeDocument(normalizedType, rawDocument);
        if (customerRepository.existsByDocument(cleanDoc)) {
            throw new BusinessException("Já existe um cliente cadastrado com este CPF/CNPJ.");
        }

        Customer customer = new Customer(UUID.randomUUID(), normalizedType, cleanDoc, name, phone, email);
        customerRepository.save(customer);

        List<AddressView> addressViews = new ArrayList<>();
        if (initialAddress != null) {
            validateCoordinates(initialAddress.latitude(), initialAddress.longitude());
            CustomerAddress addr = new CustomerAddress(
                    UUID.randomUUID(),
                    customer.getId(),
                    initialAddress.label(),
                    initialAddress.street(),
                    initialAddress.number(),
                    initialAddress.neighborhood(),
                    initialAddress.city(),
                    initialAddress.state(),
                    initialAddress.zipCode(),
                    initialAddress.reference(),
                    initialAddress.latitude(),
                    initialAddress.longitude()
            );
            addressRepository.save(addr);
            addressViews.add(toAddressView(addr));
        }

        auditService.record(
                "CUSTOMER_CREATE",
                "CUSTOMER",
                customer.getId().toString(),
                Map.of("name", customer.getName(), "document", customer.getDocument())
        );
        return toCustomerView(customer, addressViews);
    }

    @Transactional
    public CustomerView updateCustomer(UUID customerId, String name, String phone, String email, boolean active) {
        Customer customer = customerRepository.findById(customerId)
                .orElseThrow(() -> new ResourceNotFoundException("Cliente não encontrado."));
        customer.update(name, phone, email, active);
        customerRepository.save(customer);

        auditService.record(
                "CUSTOMER_UPDATE",
                "CUSTOMER",
                customer.getId().toString(),
                Map.of("name", customer.getName(), "active", customer.isActive())
        );
        return getById(customerId);
    }

    @Transactional
    public AddressView addAddress(UUID customerId, AddressInput input) {
        if (!customerRepository.existsById(customerId)) {
            throw new ResourceNotFoundException("Cliente não encontrado.");
        }
        validateCoordinates(input.latitude(), input.longitude());
        CustomerAddress addr = new CustomerAddress(
                UUID.randomUUID(),
                customerId,
                input.label(),
                input.street(),
                input.number(),
                input.neighborhood(),
                input.city(),
                input.state(),
                input.zipCode(),
                input.reference(),
                input.latitude(),
                input.longitude()
        );
        addressRepository.save(addr);
        auditService.record(
                "CUSTOMER_ADDRESS_ADD",
                "CUSTOMER_ADDRESS",
                addr.getId().toString(),
                Map.of("customerId", customerId.toString(), "hasCoordinates", addr.getLatitude() != null)
        );
        return toAddressView(addr);
    }

    @Transactional
    public AddressView updateAddress(UUID customerId, UUID addressId, AddressInput input) {
        validateCoordinates(input.latitude(), input.longitude());
        CustomerAddress addr = addressRepository.findByIdAndCustomerId(addressId, customerId)
                .orElseThrow(() -> new ResourceNotFoundException("Endereço não encontrado."));
        addr.update(
                input.label(),
                input.street(),
                input.number(),
                input.neighborhood(),
                input.city(),
                input.state(),
                input.zipCode(),
                input.reference(),
                input.latitude(),
                input.longitude()
        );
        addressRepository.save(addr);
        auditService.record(
                "CUSTOMER_ADDRESS_UPDATE",
                "CUSTOMER_ADDRESS",
                addr.getId().toString(),
                Map.of("customerId", customerId.toString())
        );
        return toAddressView(addr);
    }

    @Transactional
    public AddressView updateCoordinates(UUID customerId, UUID addressId,
                                         BigDecimal latitude, BigDecimal longitude, String reference) {
        validateCoordinates(latitude, longitude);
        CustomerAddress addr = addressRepository.findByIdAndCustomerId(addressId, customerId)
                .orElseThrow(() -> new ResourceNotFoundException("Endereço do cliente não encontrado."));
        addr.updateCoordinates(latitude, longitude, reference);
        addressRepository.save(addr);

        Map<String, Object> meta = new LinkedHashMap<>();
        meta.put("customerId", customerId.toString());
        meta.put("latitude", latitude);
        meta.put("longitude", longitude);
        auditService.record("CUSTOMER_COORDINATES_UPDATE", "CUSTOMER_ADDRESS", addr.getId().toString(), meta);
        return toAddressView(addr);
    }

    @Override
    @Transactional(readOnly = true)
    public CustomerSummary requireActiveCustomer(UUID customerId) {
        Customer c = customerRepository.findById(customerId)
                .orElseThrow(() -> new ResourceNotFoundException("Cliente não encontrado."));
        if (!c.isActive()) {
            throw new BusinessException("O cliente selecionado está inativo.");
        }
        return toSummary(c);
    }

    @Override
    @Transactional(readOnly = true)
    public Optional<CustomerSummary> findCustomer(UUID customerId) {
        return customerRepository.findById(customerId).map(CustomerService::toSummary);
    }

    @Override
    @Transactional(readOnly = true)
    public AddressSummary requireAddressBelongingToCustomer(UUID addressId, UUID customerId) {
        CustomerAddress a = addressRepository.findByIdAndCustomerId(addressId, customerId)
                .orElseThrow(() -> new BusinessException("O endereço de instalação informado não pertence a este cliente."));
        return new AddressSummary(
                a.getId(),
                a.getCustomerId(),
                a.getLabel(),
                a.formattedSummary(),
                a.getLatitude(),
                a.getLongitude()
        );
    }

    private static String normalizePersonType(String personType) {
        if (personType == null) {
            throw new BusinessException("Tipo de pessoa deve ser PF ou PJ.");
        }
        String upper = personType.trim().toUpperCase();
        if (!upper.equals("PF") && !upper.equals("PJ")) {
            throw new BusinessException("Tipo de pessoa inválido: use PF ou PJ.");
        }
        return upper;
    }

    private static String validateAndNormalizeDocument(String personType, String rawDoc) {
        String digits = rawDoc == null ? "" : rawDoc.replaceAll("\\D", "");
        int expectedLen = personType.equals("PF") ? 11 : 14;
        if (digits.length() != expectedLen) {
            throw new BusinessException(personType.equals("PF")
                    ? "CPF inválido: informe os 11 dígitos."
                    : "CNPJ inválido: informe os 14 dígitos.");
        }
        if (digits.chars().distinct().count() == 1) {
            throw new BusinessException("Documento CPF/CNPJ inválido.");
        }
        return digits;
    }

    private static void validateCoordinates(BigDecimal lat, BigDecimal lon) {
        if ((lat == null) != (lon == null)) {
            throw new BusinessException("Informe latitude e longitude juntas (ou deixe ambas em branco).");
        }
        if (lat != null) {
            if (lat.compareTo(BigDecimal.valueOf(-90)) < 0 || lat.compareTo(BigDecimal.valueOf(90)) > 0) {
                throw new BusinessException("Latitude deve estar entre -90 e 90.");
            }
            if (lon.compareTo(BigDecimal.valueOf(-180)) < 0 || lon.compareTo(BigDecimal.valueOf(180)) > 0) {
                throw new BusinessException("Longitude deve estar entre -180 e 180.");
            }
        }
    }

    private static CustomerSummary toSummary(Customer c) {
        return new CustomerSummary(c.getId(), c.getPersonType(), c.getDocument(), c.getName(), c.getPhone(), c.isActive());
    }

    private static CustomerView toCustomerView(Customer c, List<AddressView> addresses) {
        return new CustomerView(
                c.getId(),
                c.getPersonType(),
                c.getDocument(),
                c.getName(),
                c.getPhone(),
                c.getEmail(),
                c.isActive(),
                c.getCreatedAt(),
                addresses
        );
    }

    private static AddressView toAddressView(CustomerAddress a) {
        return new AddressView(
                a.getId(),
                a.getLabel(),
                a.getStreet(),
                a.getNumber(),
                a.getNeighborhood(),
                a.getCity(),
                a.getState(),
                a.getZipCode(),
                a.getReference(),
                a.getLatitude(),
                a.getLongitude()
        );
    }
}
