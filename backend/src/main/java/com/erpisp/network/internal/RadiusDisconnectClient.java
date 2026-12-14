package com.erpisp.network.internal;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import java.io.ByteArrayOutputStream;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;

/**
 * Cliente UDP puro Java compatível com RFC 5176 para envio de pacotes
 * RADIUS Disconnect-Request (Code 40) aos concentradores BNG/NAS.
 */
@Component
public class RadiusDisconnectClient {

    private static final Logger log = LoggerFactory.getLogger(RadiusDisconnectClient.class);

    private static final byte CODE_DISCONNECT_REQUEST = 40;
    private static final int CODE_DISCONNECT_ACK = 41;
    private static final int CODE_DISCONNECT_NAK = 42;

    private static final byte ATTR_USER_NAME = 1;
    private static final byte ATTR_ACCT_SESSION_ID = 44;

    private final SecureRandom random = new SecureRandom();
    private final int timeoutMs;

    public RadiusDisconnectClient(@Value("${erp.network.disconnect-timeout-ms:2500}") int timeoutMs) {
        this.timeoutMs = timeoutMs;
    }

    public record DisconnectOutcome(boolean sent, boolean acknowledged, String message) {}

    public DisconnectOutcome sendDisconnect(String nasIp, int coaPort, String sharedSecret,
                                            String username, String acctSessionId) {
        try {
            byte[] attributes = buildAttributes(username, acctSessionId);
            byte identifier = (byte) random.nextInt(256);
            int totalLength = 20 + attributes.length;

            ByteBuffer packetBuf = ByteBuffer.allocate(totalLength);
            packetBuf.put(CODE_DISCONNECT_REQUEST);
            packetBuf.put(identifier);
            packetBuf.putShort((short) totalLength);
            packetBuf.put(new byte[16]); // 16 zero octets para cálculo do Request Authenticator (RFC 5176)
            packetBuf.put(attributes);

            byte[] packetBytes = packetBuf.array();
            MessageDigest md5 = MessageDigest.getInstance("MD5");
            md5.update(packetBytes);
            md5.update(sharedSecret.getBytes(StandardCharsets.UTF_8));
            byte[] authenticator = md5.digest();
            System.arraycopy(authenticator, 0, packetBytes, 4, 16);

            try (DatagramSocket socket = new DatagramSocket()) {
                socket.setSoTimeout(timeoutMs);
                InetAddress target = InetAddress.getByName(nasIp);
                DatagramPacket request = new DatagramPacket(packetBytes, packetBytes.length, target, coaPort);
                socket.send(request);

                byte[] respBuf = new byte[512];
                DatagramPacket response = new DatagramPacket(respBuf, respBuf.length);
                socket.receive(response);

                int respCode = Byte.toUnsignedInt(respBuf[0]);
                if (respCode == CODE_DISCONNECT_ACK) {
                    return new DisconnectOutcome(true, true, "Disconnect-ACK recebido do NAS " + nasIp);
                } else if (respCode == CODE_DISCONNECT_NAK) {
                    return new DisconnectOutcome(true, false, "Disconnect-NAK retornado pelo NAS " + nasIp);
                }
                return new DisconnectOutcome(true, false, "Código RADIUS inesperado: " + respCode);
            }
        } catch (Exception ex) {
            log.warn("[erpISP-RADIUS] Falha ou timeout ao enviar Disconnect-Request para {}:{}: {}",
                    nasIp, coaPort, ex.getMessage());
            return new DisconnectOutcome(false, false, "Timeout ou inacessível (" + ex.getMessage() + ")");
        }
    }

    private static byte[] buildAttributes(String username, String acctSessionId) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        writeTlv(out, ATTR_USER_NAME, username);
        if (acctSessionId != null && !acctSessionId.isBlank()) {
            writeTlv(out, ATTR_ACCT_SESSION_ID, acctSessionId);
        }
        return out.toByteArray();
    }

    private static void writeTlv(ByteArrayOutputStream out, byte attrType, String value) {
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        int maxLen = Math.min(bytes.length, 253);
        out.write(attrType);
        out.write(2 + maxLen);
        out.write(bytes, 0, maxLen);
    }
}
