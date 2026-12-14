package com.erpisp.network.internal;

import com.erpisp.contracts.RadiusAttributeSpec;
import com.erpisp.network.AuthMode;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;

/**
 * Repositório JDBC parametrizado que sincroniza o domínio do ERP com as tabelas
 * nativas do FreeRADIUS 3 no schema `radius`.
 */
@Repository
public class RadiusSqlRepository {

    private final JdbcTemplate jdbc;

    public RadiusSqlRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public record ActiveRadiusSession(
            long radAcctId,
            String acctSessionId,
            String username,
            String nasIpAddress,
            String framedIpAddress,
            String callingStationId,
            Instant acctStartTime,
            long inputOctets,
            long outputOctets
    ) {}

    public record RadiusPostAuthEntry(
            long id,
            String username,
            String reply,
            String callingStationId,
            Instant authDate
    ) {}

    public void syncGroupAttributes(String groupCode, List<RadiusAttributeSpec> attributes) {
        jdbc.update("DELETE FROM radius.radgroupreply WHERE groupname = ?", groupCode);
        if (attributes == null || attributes.isEmpty()) {
            return;
        }
        for (RadiusAttributeSpec attr : attributes) {
            jdbc.update(
                    "INSERT INTO radius.radgroupreply (groupname, attribute, op, value) VALUES (?, ?, ?, ?)",
                    groupCode,
                    attr.attribute(),
                    attr.op(),
                    attr.value()
            );
        }
    }

    public void syncNas(String ipAddress, String shortName, String nasType,
                        String plainSecret, String description, boolean active) {
        jdbc.update("DELETE FROM radius.nas WHERE nasname = ?", ipAddress);
        if (active) {
            jdbc.update(
                    "INSERT INTO radius.nas (nasname, shortname, type, secret, description) VALUES (?, ?, ?, ?, ?)",
                    ipAddress,
                    shortName,
                    nasType,
                    plainSecret,
                    description
            );
        }
    }

    public void removeSubscriber(String username) {
        if (username == null || username.isBlank()) {
            return;
        }
        jdbc.update("DELETE FROM radius.radcheck WHERE username = ?", username);
        jdbc.update("DELETE FROM radius.radreply WHERE username = ?", username);
        jdbc.update("DELETE FROM radius.radusergroup WHERE username = ?", username);
    }

    public void syncSubscriber(String username, AuthMode authMode, String plainPassword,
                               String staticIpv4, String effectiveGroupCode, boolean enabled) {
        removeSubscriber(username);
        if (!enabled || effectiveGroupCode == null || effectiveGroupCode.isBlank()) {
            return;
        }

        if (authMode == AuthMode.PPPOE) {
            jdbc.update(
                    "INSERT INTO radius.radcheck (username, attribute, op, value) VALUES (?, 'Cleartext-Password', ':=', ?)",
                    username,
                    plainPassword != null ? plainPassword : ""
            );
        } else {
            // IPoE (DHCP / MAC / Option 82): aceita senha fixa opcional do BNG ou Auth-Type := Accept
            if (plainPassword != null && !plainPassword.isBlank()) {
                jdbc.update(
                        "INSERT INTO radius.radcheck (username, attribute, op, value) VALUES (?, 'Cleartext-Password', ':=', ?)",
                        username,
                        plainPassword
                );
            } else {
                jdbc.update(
                        "INSERT INTO radius.radcheck (username, attribute, op, value) VALUES (?, 'Auth-Type', ':=', 'Accept')",
                        username
                );
            }
        }

        // Quando estiver no grupo BLOQUEADO, omitimos Framed-IP-Address fixo para permitir o Framed-Pool de bloqueio
        if (staticIpv4 != null && !staticIpv4.isBlank() && !"BLOQUEADO".equalsIgnoreCase(effectiveGroupCode)) {
            jdbc.update(
                    "INSERT INTO radius.radreply (username, attribute, op, value) VALUES (?, 'Framed-IP-Address', ':=', ?)",
                    username,
                    staticIpv4.trim()
            );
        }

        jdbc.update(
                "INSERT INTO radius.radusergroup (username, groupname, priority) VALUES (?, ?, 1)",
                username,
                effectiveGroupCode
        );
    }

    public List<ActiveRadiusSession> findActiveSessions(String usernameFilter) {
        String baseSql = """
                SELECT radacctid,
                       acctsessionid,
                       username,
                       host(nasipaddress) AS nas_ip,
                       host(framedipaddress) AS framed_ip,
                       callingstationid,
                       acctstarttime,
                       COALESCE(acctinputoctets, 0) AS in_octets,
                       COALESCE(acctoutputoctets, 0) AS out_octets
                FROM radius.radacct
                WHERE acctstoptime IS NULL
                """;

        if (usernameFilter != null && !usernameFilter.isBlank()) {
            return jdbc.query(
                    baseSql + " AND username = ? ORDER BY acctstarttime DESC",
                    (rs, rowNum) -> mapActiveSession(
                            rs.getLong("radacctid"),
                            rs.getString("acctsessionid"),
                            rs.getString("username"),
                            rs.getString("nas_ip"),
                            rs.getString("framed_ip"),
                            rs.getString("callingstationid"),
                            rs.getTimestamp("acctstarttime"),
                            rs.getLong("in_octets"),
                            rs.getLong("out_octets")
                    ),
                    usernameFilter.trim()
            );
        }

        return jdbc.query(
                baseSql + " ORDER BY acctstarttime DESC LIMIT 200",
                (rs, rowNum) -> mapActiveSession(
                        rs.getLong("radacctid"),
                        rs.getString("acctsessionid"),
                        rs.getString("username"),
                        rs.getString("nas_ip"),
                        rs.getString("framed_ip"),
                        rs.getString("callingstationid"),
                        rs.getTimestamp("acctstarttime"),
                        rs.getLong("in_octets"),
                        rs.getLong("out_octets")
                )
        );
    }

    public List<RadiusPostAuthEntry> findRecentPostAuth(String usernameFilter) {
        String baseSql = """
                SELECT id, username, reply, callingstationid, authdate
                FROM radius.radpostauth
                """;
        if (usernameFilter != null && !usernameFilter.isBlank()) {
            return jdbc.query(
                    baseSql + " WHERE username = ? ORDER BY authdate DESC LIMIT 50",
                    (rs, i) -> new RadiusPostAuthEntry(
                            rs.getLong("id"),
                            rs.getString("username"),
                            rs.getString("reply"),
                            rs.getString("callingstationid"),
                            rs.getTimestamp("authdate").toInstant()
                    ),
                    usernameFilter.trim()
            );
        }
        return jdbc.query(
                baseSql + " ORDER BY authdate DESC LIMIT 50",
                (rs, i) -> new RadiusPostAuthEntry(
                        rs.getLong("id"),
                        rs.getString("username"),
                        rs.getString("reply"),
                        rs.getString("callingstationid"),
                        rs.getTimestamp("authdate").toInstant()
                )
        );
    }

    public java.util.Optional<Instant> findEarliestConnectionSince(String username, Instant since) {
        if (username == null || username.isBlank()) {
            return java.util.Optional.empty();
        }
        Timestamp sinceTs = Timestamp.from(since != null ? since : Instant.EPOCH);
        Timestamp earliest = jdbc.queryForObject(
                """
                SELECT MIN(ts) FROM (
                    SELECT MIN(acctstarttime) AS ts
                    FROM radius.radacct
                    WHERE LOWER(username) = LOWER(?)
                      AND acctstarttime >= ?
                    UNION ALL
                    SELECT MIN(authdate) AS ts
                    FROM radius.radpostauth
                    WHERE LOWER(username) = LOWER(?)
                      AND reply = 'Access-Accept'
                      AND authdate >= ?
                ) conn WHERE ts IS NOT NULL
                """,
                Timestamp.class,
                username.trim(), sinceTs,
                username.trim(), sinceTs
        );
        return java.util.Optional.ofNullable(earliest).map(Timestamp::toInstant);
    }

    private static ActiveRadiusSession mapActiveSession(long id, String sessionId, String username,
                                                        String nasIp, String framedIp, String mac,
                                                        Timestamp startTs, long inOctets, long outOctets) {
        return new ActiveRadiusSession(
                id,
                sessionId,
                username,
                nasIp,
                framedIp,
                mac,
                startTs != null ? startTs.toInstant() : null,
                inOctets,
                outOctets
        );
    }
}
