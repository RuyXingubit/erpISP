package com.erpisp;

import com.erpisp.shared.SecretCryptoService;
import org.junit.jupiter.api.Test;
import org.springframework.modulith.core.ApplicationModules;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

class ModulithArchitectureTest {

    @Test
    void verifiesModularBoundariesAndAcyclicDependencies() {
        ApplicationModules modules = ApplicationModules.of(ErpIspApplication.class);
        modules.verify();
    }

    @Test
    void verifiesAes256GcmAuthenticatedEncryption() {
        SecretCryptoService crypto = new SecretCryptoService("MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=");
        String encrypted1 = crypto.encrypt("RadiusSecret#2026");
        String encrypted2 = crypto.encrypt("RadiusSecret#2026");

        assertThat(encrypted1).isNotEqualTo(encrypted2); // IV aleatório por operação
        assertThat(crypto.decrypt(encrypted1)).isEqualTo("RadiusSecret#2026");
        assertThat(crypto.decrypt(encrypted2)).isEqualTo("RadiusSecret#2026");

        String tampered = encrypted1.substring(0, encrypted1.length() - 4) + "AAAA";
        assertThatThrownBy(() -> crypto.decrypt(tampered))
                .isInstanceOf(IllegalStateException.class);
    }
}
