package com.erpisp.identity.internal;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationArguments;
import org.springframework.boot.ApplicationRunner;
import org.springframework.stereotype.Component;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.concurrent.atomic.AtomicReference;

/**
 * Gerencia o token de uso único para criação do primeiro Administrador em
 * novas instalações (First-Run Setup), eliminando senhas padrão no código ou .env.
 */
@Component
public class InitialSetupTokenManager implements ApplicationRunner {

    private static final Logger log = LoggerFactory.getLogger(InitialSetupTokenManager.class);

    private final AppUserRepository userRepository;
    private final String configuredTokenOverride;
    private final SecureRandom secureRandom = new SecureRandom();
    private final AtomicReference<String> activeToken = new AtomicReference<>();

    public InitialSetupTokenManager(
            AppUserRepository userRepository,
            @Value("${erp.security.setup-token:}") String configuredTokenOverride
    ) {
        this.userRepository = userRepository;
        this.configuredTokenOverride = configuredTokenOverride;
    }

    @Override
    public void run(ApplicationArguments args) {
        if (userRepository.count() == 0) {
            String token = (configuredTokenOverride != null && !configuredTokenOverride.isBlank())
                    ? configuredTokenOverride.trim()
                    : generateRandomToken();
            activeToken.set(token);
            log.warn("""
                    
                    ================================================================================
                    [erpISP] PRIMEIRO ACESSO — NENHUM ADMINISTRADOR CADASTRADO
                    Abra o painel web do erpISP e informe o Token de Instalação de uso único abaixo:
                    
                        SETUP TOKEN: {}
                    
                    Este token expira permanentemente assim que o primeiro ADMIN for criado.
                    ================================================================================
                    """, token);
        }
    }

    public boolean verifyConstantTime(String candidate) {
        String expected = activeToken.get();
        if (expected == null || candidate == null || candidate.isBlank()) {
            return false;
        }
        byte[] a = expected.getBytes(StandardCharsets.UTF_8);
        byte[] b = candidate.trim().getBytes(StandardCharsets.UTF_8);
        return MessageDigest.isEqual(a, b);
    }

    public void invalidate() {
        activeToken.set(null);
    }

    private String generateRandomToken() {
        byte[] bytes = new byte[24];
        secureRandom.nextBytes(bytes);
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }
}
