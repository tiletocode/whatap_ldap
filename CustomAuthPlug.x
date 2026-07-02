        // ========================================
        // 1. Admin 계정 체크
        // ========================================
        String adminEmail = $accountService.getConfigValue("admin.email", "admin@whatap.io");
        String adminPassword = $accountService.getConfigValue("admin.password", "admin");

        if (adminEmail.equals($name) && adminPassword.equals($password)) {
            log("[LDAPS PLUGIN] Admin account authenticated: " + $name);
            return $name;
        }

        // ========================================
        // 2. LDAPS 설정 (설정 파일 기반)
        // ========================================
        String ldapProtocol = $accountService.getConfigValue("ldap.protocol", "ldaps");
        String ldapPort = $accountService.getConfigValue("ldap.port", "636");
        String ldapServerRaw = $accountService.getConfigValue("ldap.server", "");
        String ldapServer = ldapServerRaw == null ? "" : ldapServerRaw.trim();
        boolean useSSL = "ldaps".equals(ldapProtocol);

        // ldap.server 값이 host 또는 ldap(s)://host[:port] 형태여도 host만 추출해 사용
        if (ldapServer.startsWith("ldap://") || ldapServer.startsWith("ldaps://")) {
            try {
                java.net.URI ldapUri = new java.net.URI(ldapServer);
                if (ldapUri.getHost() != null) {
                    ldapServer = ldapUri.getHost();
                } else {
                    ldapServer = "";
                }
            } catch (java.net.URISyntaxException e) {
                logErr("[LDAPS PLUGIN] Invalid ldap.server format: " + ldapServerRaw, e);
                return "";
            }
        } else {
            int slashIndex = ldapServer.indexOf('/');
            if (slashIndex > -1) {
                ldapServer = ldapServer.substring(0, slashIndex);
            }
            int colonIndex = ldapServer.indexOf(':');
            if (colonIndex > -1) {
                ldapServer = ldapServer.substring(0, colonIndex);
            }
        }

        if (ldapServer.length() == 0) {
            logErr("[LDAPS PLUGIN] ldap.server is empty. Check front.conf ldap.server value.");
            return "";
        }

        log("[LDAPS PLUGIN] Protocol: " + ldapProtocol + ", Port: " + ldapPort + ", SSL: " + useSSL + ", Host: " + ldapServer);


        // ========================================
        // 3. LDAP 기본 설정
        // ========================================
        final String LDAP_FACTORY = "com.sun.jndi.ldap.LdapCtxFactory";
        final String BASE_DN = "DC=hc-test,DC=local";
        final int CONNECTION_TIMEOUT = 5000; // 5초
        final int READ_TIMEOUT = 5000; // 5초

        // ========================================
        // 4. 계정 정보 조회
        // ========================================
        io.whatap.base.dto.account.MonitoringAccountDTO accountDTO;
        final String defaultOU = "OU=FDS,OU=개인," + BASE_DN;
        String distinguishedName = "CN=" + $name + ",";
        io.whatap.server.front.core.cache.AccountCache accountCache =
                io.whatap.server.front.core.cache.AccountCacheFactory.getAccountCache();

        try {
            // 1) 행번으로 계정 정보 조회
            accountDTO = $accountService.getLdapAccountAndStatusToOpen($name);
            if (accountDTO == null) {
                log("[LDAPS PLUGIN] Account not found: " + $name);
                return "";
            }

            // 2) 부가정보(name2)로 OU 설정
            String name2 = accountDTO.getName2();
            if (name2 == null || !name2.startsWith("OU")) {
                distinguishedName += defaultOU;
            } else {
                distinguishedName += name2 + "," + BASE_DN;
            }
            log("[LDAPS PLUGIN] DN: " + distinguishedName);
        } catch (io.whatap.web.error.WhaTapError e) {
            log("[LDAPS PLUGIN] Account lookup failed: " + $name);
            return "";
        }

        // ========================================
        // 5. JNDI 환경 설정
        // ========================================
        java.util.Hashtable env = new java.util.Hashtable();
        env.put(javax.naming.Context.INITIAL_CONTEXT_FACTORY, LDAP_FACTORY);
        env.put("com.sun.jndi.ldap.connect.timeout", String.valueOf(CONNECTION_TIMEOUT));
        env.put("com.sun.jndi.ldap.read.timeout", String.valueOf(READ_TIMEOUT));

        // 인증 방식: Simple Authentication
        env.put(javax.naming.Context.SECURITY_AUTHENTICATION, "simple");
        env.put(javax.naming.Context.SECURITY_PRINCIPAL, distinguishedName);
        env.put(javax.naming.Context.SECURITY_CREDENTIALS, $password);

        int accountId = accountDTO.getId().intValue();

        // ========================================
        // 6. LDAPS 서버 순차 연결 시도 (Failover)
        // ========================================
        String LDAP_URL = ldapProtocol + "://" + ldapServer + ":" + ldapPort;

        log("[LDAPS PLUGIN] Attempting connection " + LDAP_URL);

        env.put(javax.naming.Context.PROVIDER_URL, LDAP_URL);

        // LDAPS 사용 시 SSL 프로토콜 설정
        if (useSSL) {
            env.put(javax.naming.Context.SECURITY_PROTOCOL, "ssl");
        }

        javax.naming.directory.DirContext ctx = null;
        try {
            // LDAPS 연결 시도
            ctx = new javax.naming.directory.InitialDirContext(env);

            log("[LDAPS PLUGIN] ✓ Authentication successful - User: " + $name + ", Server: " + ldapServer);
            return accountDTO.getEmail();

        } catch (javax.naming.CommunicationException e) {
            // 통신 오류
            logErr("[LDAPS PLUGIN] Connection failed on " + ldapServer, e);

        } catch (javax.naming.AuthenticationException e) {
            // 인증 실패 (잘못된 비밀번호 등)
            if (accountDTO != null) {
                accountCache.removeAccount(accountId);
            }
            logErr("[LDAPS PLUGIN] Authentication failed for user: " + $name, e);
            return "";

        } catch (javax.naming.NamingException e) {
            // 기타 LDAP 에러
            if (accountDTO != null) {
                accountCache.removeAccount(accountId);
            }
            logErr("[LDAPS PLUGIN] LDAP error on server: " + ldapServer, e);
            return "";

        } catch (Exception e) {
            // 예상치 못한 오류
            if (accountDTO != null) {
                accountCache.removeAccount(accountId);
            }
            logErr("[LDAPS PLUGIN] Unexpected error", e);
        } finally {
            // 리소스 정리
            if (ctx != null) {
                try {
                    ctx.close();
                } catch (javax.naming.NamingException e) {
                    // 무시
                }
            }
        }


        log("[LDAPS PLUGIN] Authentication failed after trying all servers");
        return "";