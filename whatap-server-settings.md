# Whatap Server 설정 가이드 (Windows AD 연동 분리본)

작성일: 2026-07-02
대상: Whatap 구동 서버 (Rocky Linux 8.1)
연동 대상 도메인: hc-test.local
연동 대상 AD 서버 IP: 158.247.232.115
연동 대상 LDAP FQDN: dc1.hc-test.local

## 1) 목적

이 문서는 Whatap 서버에서 수행할 작업만 정리합니다.
Windows AD 서버(AD DS/AD CS) 구성은 windows-server-settings.md를 참고합니다.

## 2) 사전 조건

- Windows AD 서버에서 도메인 hc-test.local 생성 완료
- AD CS 구성 완료
- Root CA 인증서 추출 가능 (예: C:\temp\RootCA.cer)
- Whatap 서버에서 AD 서버(158.247.232.115)로 636 포트 접근 가능

## 3) 이름 해석 설정 (Whatap 서버)

DNS가 없다면 Whatap 서버 hosts 파일에 아래를 추가합니다.

```bash
echo '158.247.232.115 dc1.hc-test.local' | sudo tee -a /etc/hosts
```

확인:

```bash
getent hosts dc1.hc-test.local
ping -c 1 dc1.hc-test.local
```

성공 기준:

- `dc1.hc-test.local`이 `158.247.232.115`로 조회

## 4) Root CA 인증서 배치

Windows AD 서버에서 내보낸 Root CA 파일을 Whatap 서버로 복사합니다.

예시:

- 소스: `C:\temp\RootCA.cer` (Windows AD 서버)
- 대상: `/sw/whatap/ca/RootCA.cer` (Rocky Linux)

복사 예시 (Windows -> Rocky):

```bash
sudo mkdir -p /sw/whatap/ca
scp Administrator@158.247.232.115:/c$/temp/RootCA.cer /sw/whatap/ca/RootCA.cer
```

파일 확인:

```bash
ls -l /sw/whatap/ca/RootCA.cer

# Windows에서 내보낸 .cer는 DER인 경우가 많으므로 -inform DER로 확인
openssl x509 -inform DER -in /sw/whatap/ca/RootCA.cer -noout -subject -issuer -dates -fingerprint -sha1

# (선택) PEM으로 변환 후 확인
openssl x509 -inform DER -in /sw/whatap/ca/RootCA.cer -out /sw/whatap/ca/RootCA.pem
openssl x509 -in /sw/whatap/ca/RootCA.pem -noout -subject -issuer -dates
```

참고:

- `unable to load certificate ... Expecting: TRUSTED CERTIFICATE` 오류는 PEM이 아닌 DER 파일을 PEM으로 읽으려 할 때 주로 발생
- Java `keytool` import는 DER 형식 `.cer`도 그대로 사용 가능


## 5) Java Truststore 등록 (Whatap 서버)

```bash
sudo keytool -importcert -alias hc_root_ca -file /sw/whatap/ca/RootCA.cer -keystore "$JAVA_HOME/lib/security/cacerts" -storepass changeit -noprompt
```

검증:

```bash
keytool -list -keystore "$JAVA_HOME/lib/security/cacerts" -storepass changeit | grep hc_root_ca

# 상세 검증(알고리즘/키 길이/유효기간)
keytool -list -v -alias hc_root_ca -keystore "$JAVA_HOME/lib/security/cacerts" -storepass changeit \
	| egrep "Owner:|Issuer:|Valid from:|Signature algorithm name:|Subject Public Key Algorithm:"
```

판정:

- `Signature algorithm name`이 SHA256 이상인지 확인
- 공개키가 RSA 2048 이상인지 확인
- 약한 알고리즘 경고가 보이면 여기서 중단하고 Windows AD CS에서 재발급 후 재등록

주의:

- ldap.server를 ldaps://dc1.hc-test.local:636 으로 사용할 경우
- AD 서버 인증서 CN 또는 SAN에 dc1.hc-test.local이 포함되어야 TLS 검증 오류를 피할 수 있습니다.

## 6) Whatap 설정 파일 반영

front.conf 확인:

```properties
ldap_ad_enabled=true
ui_ldap_ad_enabled=true
ui_ldap_ad_provider=11st
ldap.protocol=ldaps
ldap.port=636
ldap.server=ldaps://dc1.hc-test.local:636

use_custom_login_plugin=true
enable_whatap_email_login=false
disable_create_account=true
disable_lost_password=true
account_password_change_later=true
enable_reset_password=false
login_attempts_enabled=false
```

CustomAuthPlug.x 확인:

- BASE_DN 값이 DC=hc-test,DC=local
- ldap.protocol/ldap.port를 front.conf와 동일 정책으로 사용

## 7) 연결 점검

```bash
# TCP 636 연결 확인
nc -vz dc1.hc-test.local 636
nc -vz 158.247.232.115 636

# TLS 핸드셰이크 및 인증서 이름 확인
echo | openssl s_client -connect dc1.hc-test.local:636 -servername dc1.hc-test.local -verify_return_error 2>/tmp/ldaps_check.log

# 서버 인증서 Subject/SAN 추출
echo | openssl s_client -connect dc1.hc-test.local:636 -servername dc1.hc-test.local 2>/dev/null \
	| openssl x509 -noout -subject -issuer -dates -ext subjectAltName
```

성공 기준:

- `nc -vz` 결과가 succeeded
- `openssl s_client`에서 verify error 없이 핸드셰이크 성공
- Subject 또는 SAN에 `dc1.hc-test.local` 포함

참고:

- `nc`가 없으면 `sudo dnf install -y nmap-ncat`로 설치
- `openssl s_client` 로그는 `/tmp/ldaps_check.log`에서 확인

## 8) 동작 점검

1. 정상 로그인
- 계정: 11111, 22222, 33333
- 기대: 정상 인증 및 로그인 성공

2. 중복 사번 분기 검증
- 동일 사번(예: 99999) 다중 OU 생성 후 교차 로그인
- 기대: 의도한 OU로만 인증

3. 실패 시나리오
- 미존재 사용자/잘못된 비밀번호
- 기대: 500 오류 없이 실패 메시지

## 9) 빠른 체크리스트

- [ ] dc1.hc-test.local 이름 해석 가능
- [ ] Root CA truststore 등록 완료
- [ ] front.conf가 ldaps://dc1.hc-test.local:636 사용
- [ ] CustomAuthPlug.x BASE_DN=DC=hc-test,DC=local
- [ ] 636 포트 연결 성공
- [ ] TLS 핸드셰이크 및 인증서 CN/SAN 검증 완료
- [ ] keytool 경고(MD5withRSA, 512-bit 등) 없이 정책 충족 확인
- [ ] 로그인 시나리오 3종 확인
