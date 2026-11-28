// SPDX-License-Identifier: Apache-2.0
package io.github.muntashirakon.adb;

import java.net.Socket;
import java.security.KeyManagementException;
import java.security.NoSuchAlgorithmException;
import java.security.Principal;
import java.security.PrivateKey;
import java.security.cert.X509Certificate;
import javax.net.ssl.KeyManager;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManager;
import javax.net.ssl.X509ExtendedKeyManager;
import javax.net.ssl.X509TrustManager;

/** Platform TLS for the controller's local ADB transport. */
public final class SslUtils {
    private SslUtils() { }

    public static boolean isCustomConscrypt() { return false; }

    public static SSLContext getSslContext(KeyPair identity) throws NoSuchAlgorithmException, KeyManagementException {
        // libadb 3.1.1 caches the first key manager process-wide. Each TLS session
        // must instead use the identity selected for that pairing or connection.
        SSLContext context = SSLContext.getInstance("TLSv1.3");
        context.init(new KeyManager[]{new AdbClientKeyManager(identity)}, new TrustManager[]{ADB_PEER}, null);
        return context;
    }

    // Preserve libadb's trust policy for this local transport. The pairing
    // exchange authenticates the peer with the one-time system pairing code.
    private static final X509TrustManager ADB_PEER = new X509TrustManager() {
        @Override public void checkClientTrusted(X509Certificate[] chain, String authType) { }
        @Override public void checkServerTrusted(X509Certificate[] chain, String authType) { }
        @Override public X509Certificate[] getAcceptedIssuers() { return new X509Certificate[0]; }
    };

    private static final class AdbClientKeyManager extends X509ExtendedKeyManager {
        private static final String ALIAS = "adb-rsa";
        private final KeyPair identity;

        AdbClientKeyManager(KeyPair identity) { this.identity = identity; }

        @Override public String[] getClientAliases(String type, Principal[] issuers) {
            return "RSA".equals(type) ? new String[]{ALIAS} : null;
        }

        @Override public String chooseClientAlias(String[] types, Principal[] issuers, Socket socket) {
            for (String type : types) if ("RSA".equals(type)) return ALIAS;
            return null;
        }

        @Override public String[] getServerAliases(String type, Principal[] issuers) { return null; }
        @Override public String chooseServerAlias(String type, Principal[] issuers, Socket socket) { return null; }

        @Override public X509Certificate[] getCertificateChain(String alias) {
            return ALIAS.equals(alias) ? new X509Certificate[]{(X509Certificate) identity.getCertificate()} : null;
        }

        @Override public PrivateKey getPrivateKey(String alias) {
            return ALIAS.equals(alias) ? identity.getPrivateKey() : null;
        }
    }
}
