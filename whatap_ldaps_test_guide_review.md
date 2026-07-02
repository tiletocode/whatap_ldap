# WhaTap LDAPS 테스트 가이드 점검 및 실행용 정리본

작성일: 2026-07-02
대상 문서: WhaTap_LDAPS_Test_Guide.pdf

관련 설정 소스:
- front.conf
- CustomAuthPlug.x

## 1) 점검 결론

판정: **보완 필요 (중요 항목 존재)**

원본 문서는 큰 흐름은 맞지만, 실제 작업 단계에서 실패를 유발할 수 있는 누락/모호점이 있습니다. 아래 항목을 보완하면 바로 작업 가능한 수준입니다.

## 1-1) 현재 저장소 기준 실측값

아래 값은 현재 저장소 파일에서 확인한 값입니다.

front.conf:
- ldap_ad_enabled=true
- ui_ldap_ad_enabled=true
- ui_ldap_ad_provider=11st
- ldap.server=ldaps://dc1.hc-test.local:636

CustomAuthPlug.x:
- ldap.protocol 기본값: ldaps
- ldap.port 기본값: 636
- LDAP 대상 서버(front.conf): hc-test.local (실서버 IP: 158.247.232.115)
- BASE_DN: DC=hc-test,DC=local

해석:
- 현재 저장소는 front.conf와 플러그인 모두 ldaps/636 + hc-test.local 도메인 기준으로 정합성이 맞춰진 상태입니다.

## 2) 주요 이슈 (원본 PDF 기준)

1. 체크박스/특수문자 깨짐
- "򻹧" 같은 깨진 문자가 포함되어 있어, 실제로 무엇을 선택하라는 지시인지 불명확합니다.
- 조치: 각 단계에서 선택 항목을 명시적으로 텍스트화했습니다.

2. OS 문맥과 명령 예시 불일치
- 문서는 Windows Server 기준인데, `keytool` 예시는 `$JAVA_HOME/...`(리눅스 스타일)로 표기되어 있습니다.
- 조치: Windows 기준 `%JAVA_HOME%` 또는 절대 경로 방식으로 수정했습니다.

3. LDAPS 활성화 전제 누락
- AD CS 설치만으로 항상 즉시 LDAPS가 정상 동작하는 것으로 보일 수 있습니다.
- 실제로는 DC 인증서(EKU: Server Authentication), DNS/FQDN, 방화벽 636, 서비스 재시작 여부 확인이 필요합니다.
- 조치: 사전 점검 체크리스트를 추가했습니다.

4. 검증 방법 부족
- "정상 로그인"만 있고 네트워크/인증서/바인드 단계별 진단 포인트가 부족합니다.
- 조치: 포트, 인증서, 계정 검색/바인드까지 단계별 확인 절차를 추가했습니다.

## 3) 실행 전 체크리스트

- [ ] AD DS 설치 완료, 도메인: `hc-test.local`
- [ ] 테스트 AD 서버 IP 확인: 158.247.232.115
- [ ] DNS 또는 hosts에서 `dc1.hc-test.local -> 158.247.232.115` 해석 확인
- [ ] AD CS(Enterprise Root CA) 구성 완료
- [ ] DC 개인 인증서에 Server Authentication EKU 포함
- [ ] TCP 636 인바운드 허용(Windows Firewall / 보안장비)
- [ ] WhaTap 서버에서 DC로 636 통신 가능
- [ ] Root CA 인증서를 WhaTap 서버 truststore에 import 완료

## 4) 실행 절차 (보완본)

아래 절차는 Windows Server 2022에서 GUI 마법사(Installation Type, Server Selection 등) 대신 PowerShell로 수행하는 방법입니다.
모든 명령은 관리자 권한 PowerShell에서 실행합니다.

### Step 1. AD DS 설치 및 도메인 생성

```powershell
# 1) AD DS 역할 설치
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools

# 2) 새 포리스트 생성 (재부팅 포함)
# DSRM 비밀번호는 실행 시 프롬프트로 입력
Install-ADDSForest `
	-DomainName "hc-test.local" `
	-DomainNetbiosName "HCTEST" `
	-InstallDNS `
	-SafeModeAdministratorPassword (Read-Host "DSRM Password" -AsSecureString) `
	-Force:$true
```

검증:
```powershell
dcdiag /v
```

### Step 2. AD CS 설치 및 DC 인증서 확인

```powershell
# 1) AD CS(CA) 역할 설치
Install-WindowsFeature ADCS-Cert-Authority -IncludeManagementTools

# 2) Enterprise Root CA 구성
Install-AdcsCertificationAuthority `
	-CAType EnterpriseRootCA `
	-CryptoProviderName "RSA#Microsoft Software Key Storage Provider" `
	-HashAlgorithmName SHA256 `
	-KeyLength 2048 `
	-ValidityPeriod Years `
	-ValidityPeriodUnits 10 `
	-Force:$true

# 3) LDAPS 포트 허용 (필요 시)
New-NetFirewallRule -DisplayName "LDAPS 636 Inbound" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 636
```

검증:
```powershell
# DC 개인 인증서 중 Server Authentication EKU 확인
Get-ChildItem Cert:\LocalMachine\My |
	Where-Object { $_.EnhancedKeyUsageList.FriendlyName -contains "Server Authentication" } |
	Select-Object Subject, Thumbprint, NotAfter

# 636 리스닝 상태 확인
netstat -ano | findstr :636
```

### Step 3. OU/사용자 생성 (테스트 데이터)

```powershell
Import-Module ActiveDirectory

$baseDn = "DC=hc-test,DC=local"

# OU 생성
New-ADOrganizationalUnit -Name "HyundaiCard" -Path $baseDn -ErrorAction SilentlyContinue
New-ADOrganizationalUnit -Name "Users" -Path "OU=HyundaiCard,$baseDn" -ErrorAction SilentlyContinue

New-ADOrganizationalUnit -Name "HyundaiCapital" -Path $baseDn -ErrorAction SilentlyContinue
New-ADOrganizationalUnit -Name "Users" -Path "OU=HyundaiCapital,$baseDn" -ErrorAction SilentlyContinue

New-ADOrganizationalUnit -Name "HyundaiCommercial" -Path $baseDn -ErrorAction SilentlyContinue
New-ADOrganizationalUnit -Name "Users" -Path "OU=HyundaiCommercial,$baseDn" -ErrorAction SilentlyContinue

# 테스트 사용자 생성 (초기 비밀번호는 예시값, 운영 정책에 맞게 변경)
$pw = ConvertTo-SecureString "TempP@ssw0rd!" -AsPlainText -Force

New-ADUser -Name "11111" -SamAccountName "11111" -UserPrincipalName "11111@hc-test.local" -Path "OU=Users,OU=HyundaiCard,$baseDn" -AccountPassword $pw -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false -ErrorAction SilentlyContinue
New-ADUser -Name "22222" -SamAccountName "22222" -UserPrincipalName "22222@hc-test.local" -Path "OU=Users,OU=HyundaiCapital,$baseDn" -AccountPassword $pw -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false -ErrorAction SilentlyContinue
New-ADUser -Name "33333" -SamAccountName "33333" -UserPrincipalName "33333@hc-test.local" -Path "OU=Users,OU=HyundaiCommercial,$baseDn" -AccountPassword $pw -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false -ErrorAction SilentlyContinue
```

검증:
```powershell
Get-ADUser -Filter 'SamAccountName -in "11111","22222","33333"' -SearchBase "DC=hc-test,DC=local" | Select-Object SamAccountName, DistinguishedName
```

주의:
- 테스트 계정 속성(암호 만료 정책 등)은 운영 정책과 분리해서 관리

### Step 4. Root CA 내보내기 및 WhaTap 서버 반영

```powershell
# 1) Root CA 인증서 내보내기
New-Item -ItemType Directory -Path C:\temp -Force | Out-Null
certutil -ca.cert C:\temp\RootCA.cer

# 2) 필요 시 WhaTap 서버로 전달 (예: 파일 공유 경로)
# Copy-Item C:\temp\RootCA.cer \\whatap-server\c$\temp\RootCA.cer
```

Windows(Java) import 예시:

```powershell
keytool -importcert -alias hc_root_ca -file C:\temp\RootCA.cer -keystore "%JAVA_HOME%\lib\security\cacerts" -storepass changeit -noprompt
```

검증:

```powershell
keytool -list -keystore "%JAVA_HOME%\lib\security\cacerts" -storepass changeit | findstr hc_root_ca
```

### Step 5. WhaTap 설정 반영

원본 가이드의 핵심 설정은 유지하되, 아래 값 검증 필요:

```properties
ldap_ad_enabled = true
ui_ldap_ad_enabled = true
ui_ldap_ad_provider = 11st
use_custom_login_plugin = true
enable_whatap_email_login = false
disable_create_account = true
disable_lost_password = true
account_password_change_later = true
enable_reset_password = false
login_attempts_enabled = false
ldap.server = ldaps://dc1.hc-test.local:636
```

필수 확인:
- `ui_ldap_ad_provider = 11st` 값이 실제 운영/테스트 정책에 맞는지
- 플러그인에서 사용자 검색 base DN/필터가 Multi-OU 구조와 일치하는지

현재 저장소 적용 권장안:

```properties
# 기존
# ldap.server=ldap://standcharted.ldap.co.kr

# LDAPS 테스트 시 권장
ldap.server=ldaps://dc1.hc-test.local:636
```

도메인-IP 매핑 예시(테스트 서버에서 DNS 미구성 시):

```text
158.247.232.115 dc1.hc-test.local
```

주의:
- `front.conf`와 `CustomAuthPlug.x`의 프로토콜/포트 정책이 다르면 장애 분석이 어려워집니다.
- 테스트 중에는 한 가지 경로(예: ldaps/636)만 사용하도록 고정하세요.

### Step 5-1. 플러그인 정합성 체크 (현재 저장소 기준)

1. `CustomAuthPlug.x`의 `BASE_DN`이 실제 테스트 도메인과 일치하는지 확인
2. `front.conf`의 `ldap.server`가 `ldaps://dc1.hc-test.local:636`로 설정되어 있는지 확인
3. `ldap.protocol`, `ldap.port` 설정 오버라이드 여부 확인

체크 포인트:
- `BASE_DN = DC=hc-test,DC=local`로 맞춘 상태인지 확인합니다.

### Step 6. 연결/인증 사전 진단

WhaTap 서버에서 먼저 확인:

```powershell
Test-NetConnection dc1.hc-test.local -Port 636
Test-NetConnection 158.247.232.115 -Port 636
```

성공 기준:
- `TcpTestSucceeded : True`

실패 시 우선 점검:
- DNS 해석, 방화벽, 인증서 신뢰 체인, DC 서비스 상태

## 5) 핵심 테스트 시나리오 (실행형)

1. 법인별 정상 로그인
- 입력: `11111`, `22222`, `33333`
- 기대: 각 OU 경로 기준 정상 인증 및 로그인 성공

2. 중복 사번 격리 검증
- `HyundaiCard/Users`와 `HyundaiCapital/Users`에 `99999` 각각 생성(서로 다른 암호)
- 기대: 플러그인이 의도한 법인 OU로만 인증, 오인증 없음

3. 예외/실패 처리
- 미존재 ID 또는 틀린 비밀번호 입력
- 기대: 시스템 에러(500) 없이 로그인 실패 메시지 반환, AD 실패 로그 확인 가능

## 6) 작업 완료 기준 (Definition of Done)

- [ ] 636 포트 통신 성공
- [ ] CA 신뢰 등록 완료 및 재기동 후 유지 확인
- [ ] 3개 법인 계정 로그인 성공
- [ ] 중복 사번 교차 인증 차단 확인
- [ ] 실패 시나리오에서 500 없이 정상 실패 처리
- [ ] front.conf / CustomAuthPlug.x / 테스트 도메인 값 정합성 확인
- [ ] hc-test.local 이 158.247.232.115로 해석되고 LDAPS 인증서 검증이 정상 동작

## 7) 참고

- 원본 PDF는 절차 방향성은 적절하나, 실행 안정성을 위해 본 문서의 보완 체크를 반드시 적용 권장

## 8) 즉시 실행 순서 (현재 저장소용)

1. front.conf의 `ldap.server`를 LDAPS URL로 확정
2. CustomAuthPlug.x의 BASE_DN/서버목록을 테스트 도메인과 일치시킴
3. WhaTap 서버 truststore에 Root CA 등록
4. 636 포트 통신 확인 후 로그인 3종 + 중복 사번 + 실패 시나리오 수행
