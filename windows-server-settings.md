# Windows Server 2022 설정 가이드 (도메인 미구성 상태)

작성일: 2026-07-02
대상: AD/LDAPS 테스트용 Windows Server 2022
목표 도메인: hc-test.local
목표 AD 서버 IP: 158.247.232.115

## 1) 이름 개념 정리 (가장 많이 헷갈리는 부분)

- 컴퓨터 이름(Hostname): 예) DC1
- 도메인 이름(FQDN): 예) hc-test.local

중요:
- DC1은 서버 "장비 이름"입니다.
- hc-test.local은 AD에서 생성할 "도메인 이름"입니다.
- 둘은 서로 다른 값이며, 보통 함께 사용하면 최종 FQDN은 dc1.hc-test.local 형태가 됩니다.

왜 DC1을 예시로 쓰는가:
- Domain Controller 1 이라는 관례적 이름이라 운영자가 역할을 알아보기 쉽습니다.
- 반드시 DC1일 필요는 없습니다. 예: AD01, LDAPDC, WIN2022-AD 등도 가능

권장:
- 컴퓨터 이름은 짧고 역할이 보이게 설정
- 도메인은 계획한 값(hc-test.local)으로 고정

## 2) 사전 준비

관리자 PowerShell에서 실행합니다.

```powershell
# 관리자 권한 확인용
whoami

# 서버 고정 IP가 필요한 환경이면 먼저 네트워크를 고정하세요.
# (예시는 생략, 운영 네트워크 정책에 맞게 설정)
```

## 3) 컴퓨터 이름 설정

아래 명령은 "컴퓨터 이름"만 바꿉니다. 도메인을 만드는 명령이 아닙니다.

```powershell
# NewName은 서버의 호스트명입니다. 도메인 이름(hc-test.local)을 넣는 자리가 아닙니다.
# DC1은 예시일 뿐이며, AD01 같은 다른 이름으로 바꿔도 됩니다.
# 이 명령 실행 후 서버가 재부팅됩니다.
Rename-Computer -NewName "DC1" -Force -Restart
```

설명:
- NewName=DC1: 서버 장비명 변경
- hc-test.local: 다음 단계 Install-ADDSForest 에서 설정

## 4) AD DS 설치 및 새 도메인(hc-test.local) 생성

재부팅 후 관리자 PowerShell에서 실행합니다.

```powershell
# AD DS 역할 설치
Install-WindowsFeature AD-Domain-Services -IncludeManagementTools
```

```powershell
# 새 포리스트/도메인 생성
# 여기서 DomainName이 실제 AD 도메인이 됩니다.
Install-ADDSForest `
  -DomainName "hc-test.local" `
  -DomainNetbiosName "HCTEST" `
  -InstallDNS `
  -SafeModeAdministratorPassword (Read-Host "DSRM Password" -AsSecureString) `
  -Force:$true
```

# Password: Gkekfjstm1234%^&*

설명:
- DomainName=hc-test.local: 실제 AD 도메인 값
- DomainNetbiosName=HCTEST: 레거시 NetBIOS 이름
- InstallDNS: AD 통합 DNS 함께 구성
- SafeModeAdministratorPassword: DSRM 복구모드 비밀번호

## 5) 도메인 생성 확인

```powershell
Get-ADDomain
Get-ADForest
dcdiag /v
```

성공 기준:
- DNSRoot가 hc-test.local
- 도메인/포리스트 조회 정상
- dcdiag 치명 오류 없음

## 5-1) AD 사용자/OU 생성 워크북 (Step-by-Step)

AD 사용자 계정이 없는 상태에서 테스트용 OU/사용자를 생성하는 절차입니다.
모든 명령은 관리자 PowerShell 기준입니다.

### Step 1. ActiveDirectory 모듈 로드

```powershell
Import-Module ActiveDirectory
```

### Step 2. OU 구조 생성

```powershell
$baseDn = "DC=hc-test,DC=local"

# 법인 OU
New-ADOrganizationalUnit -Name "HyundaiCard" -Path $baseDn -ErrorAction SilentlyContinue
New-ADOrganizationalUnit -Name "HyundaiCapital" -Path $baseDn -ErrorAction SilentlyContinue
New-ADOrganizationalUnit -Name "HyundaiCommercial" -Path $baseDn -ErrorAction SilentlyContinue

# Users OU
New-ADOrganizationalUnit -Name "Users" -Path "OU=HyundaiCard,$baseDn" -ErrorAction SilentlyContinue
New-ADOrganizationalUnit -Name "Users" -Path "OU=HyundaiCapital,$baseDn" -ErrorAction SilentlyContinue
New-ADOrganizationalUnit -Name "Users" -Path "OU=HyundaiCommercial,$baseDn" -ErrorAction SilentlyContinue
```

### Step 3. 테스트 사용자 생성

```powershell
# 테스트용 초기 비밀번호 입력
$pw = Read-Host "Initial password for test users" -AsSecureString

New-ADUser -Name "11111" -SamAccountName "11111" -UserPrincipalName "11111@hc-test.local" -Path "OU=Users,OU=HyundaiCard,$baseDn" -AccountPassword $pw -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false -ErrorAction SilentlyContinue
New-ADUser -Name "22222" -SamAccountName "22222" -UserPrincipalName "22222@hc-test.local" -Path "OU=Users,OU=HyundaiCapital,$baseDn" -AccountPassword $pw -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false -ErrorAction SilentlyContinue
New-ADUser -Name "33333" -SamAccountName "33333" -UserPrincipalName "33333@hc-test.local" -Path "OU=Users,OU=HyundaiCommercial,$baseDn" -AccountPassword $pw -Enabled $true -PasswordNeverExpires $true -ChangePasswordAtLogon $false -ErrorAction SilentlyContinue
```

### Step 4. 생성 결과 검증

```powershell
Get-ADUser -Filter 'SamAccountName -eq "11111" -or SamAccountName -eq "22222" -or SamAccountName -eq "33333"' -SearchBase "DC=hc-test,DC=local" |
  Select-Object SamAccountName, DistinguishedName, Enabled
```

성공 기준:
- 11111, 22222, 33333 계정 조회
- Enabled 값이 True
- 각 계정이 예상 OU 경로에 배치됨

주의:
- 운영 환경 비밀번호 정책에 따라 계정 생성이 거부될 수 있으므로 정책에 맞는 비밀번호 사용
- 테스트 완료 후 계정 비활성화/삭제 정책을 별도로 준비

## 6) DNS 또는 hosts 매핑 확인

WhaTap 서버에서 dc1.hc-test.local이 158.247.232.115로 해석되어야 합니다.

### 방법 A: DNS 레코드 사용 (권장)

```powershell
# AD DNS 서버에서 실행
Add-DnsServerResourceRecordA -Name "@" -ZoneName "hc-test.local" -IPv4Address "158.247.232.115"
Add-DnsServerResourceRecordA -Name "dc1" -ZoneName "hc-test.local" -IPv4Address "158.247.232.115"
```

참고:
- LDAPS 접속 대상은 도메인 루트(hc-test.local)보다 호스트 FQDN(dc1.hc-test.local) 사용을 권장합니다.

## 7) AD CS 설치 및 LDAPS 준비

```powershell
Install-WindowsFeature ADCS-Cert-Authority -IncludeManagementTools
```

```powershell
Install-AdcsCertificationAuthority `
  -CAType EnterpriseRootCA `
  -CryptoProviderName "RSA#Microsoft Software Key Storage Provider" `
  -HashAlgorithmName SHA256 `
  -KeyLength 2048 `
  -ValidityPeriod Years `
  -ValidityPeriodUnits 10 `
  -Force:$true
```

### 7-1) Root CA 인증서 생성/내보내기 (Whatap 전달용)

AD CS(Enterprise Root CA) 구성이 완료되면 Root CA 인증서를 내보내서 Whatap 서버에 전달합니다.

```powershell
# Root CA 인증서 내보내기
New-Item -ItemType Directory -Path C:\temp -Force | Out-Null

# 로컬 머신 인증서 저장소에서 CA 인증서 선택 후 내보내기
$caCert = Get-ChildItem Cert:\LocalMachine\CA |
  Sort-Object NotAfter -Descending |
  Select-Object -First 1

Export-Certificate -Cert $caCert -FilePath C:\temp\RootCA.cer -Type CERT -Force
```

검증:

```powershell
ls C:\temp\RootCA.cer

$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2("C:\temp\RootCA.cer")
$cert | Select-Object Subject, Issuer, Thumbprint, NotAfter
```

성공 기준:
- Subject 확인
- Issuer 확인
- Thumbprint 확인
- NotAfter(만료일) 확인

참고:
- 환경에 따라 `certutil -ca.cert C:\temp\RootCA.cer` 명령이 인자 오류를 낼 수 있어 `Export-Certificate` 사용을 권장

설명:
- 내보낸 `C:\temp\RootCA.cer` 파일을 Whatap 서버로 복사해 truststore 등록에 사용
- Whatap 서버 절차는 whatap-server-settings.md의 "4) Root CA 인증서 배치" 참고

```powershell
# 636 인바운드 허용
New-NetFirewallRule -DisplayName "LDAPS 636 Inbound" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 636
```

검증:

```powershell
Get-ChildItem Cert:\LocalMachine\My |
  Where-Object { $_.EnhancedKeyUsageList.FriendlyName -contains "Server Authentication" } |
  Select-Object Subject, DnsNameList, Thumbprint, NotAfter

netstat -ano | findstr :636
```

중요:
- ldap.server를 ldaps://dc1.hc-test.local:636 으로 사용할 경우
- 서버 인증서 CN 또는 SAN에 dc1.hc-test.local이 포함되어야 TLS 검증 오류를 피할 수 있습니다.

## 8) Windows 인증서 작업 테스트 워크북 (Step-by-Step)

아래 절차는 "인증서가 LDAPS 요구사항(dc1.hc-test.local)에 맞는지"를 검증하기 위한 실행형 워크북입니다.
모든 명령은 관리자 PowerShell 기준입니다.

### Step 1. DNS/FQDN 사전 확인

```powershell
Resolve-DnsName dc1.hc-test.local
```

성공 기준:
- A 레코드가 158.247.232.115로 조회됨

### Step 2. 현재 DC 인증서 상태 확인

```powershell
Get-ChildItem Cert:\LocalMachine\My |
  Where-Object { $_.EnhancedKeyUsageList.FriendlyName -contains "Server Authentication" } |
  Select-Object Subject, DnsNameList, Thumbprint, NotAfter
```

성공 기준:
- Server Authentication EKU 포함
- Subject 또는 DnsNameList(SAN)에 dc1.hc-test.local 포함

### Step 3. 자동 등록 강제 실행 (권장)

```powershell
gpupdate /force
certutil -pulse
```

설명:
- 도메인 정책/자동 등록으로 DC 인증서를 다시 받도록 트리거

### Step 4. 인증서 재확인


### 4-1) 인증서 생성 정책(Windows 담당) 안내

인증서 "생성/재발급 정책"은 Windows AD CS에서 관리합니다.
Whatap 서버에서는 생성하지 않고, 전달받은 인증서를 검증/등록만 수행합니다.

정책 기준(Windows 측):

- 서명 알고리즘: SHA256 이상
- 키 길이: RSA 2048 이상

약한 알고리즘(MD5withRSA, 512-bit 등) 경고가 보이면 Whatap 서버에서 계속 진행하지 말고,
Windows 문서의 인증서 워크북 절차에서 재발급 후 다시 전달받아야 합니다.

참고 문서:

- windows-server-settings.md ("7-1 Root CA 인증서 생성/내보내기", "8) Windows 인증서 작업 테스트 워크북")

```powershell
Get-ChildItem Cert:\LocalMachine\My |
  Where-Object { $_.EnhancedKeyUsageList.FriendlyName -contains "Server Authentication" } |
  Sort-Object NotAfter -Descending |
  Select-Object -First 3 Subject, DnsNameList, Thumbprint, NotAfter
```

판정:
- 최신 인증서에 dc1.hc-test.local이 없으면 CA 템플릿/등록 정책 확인 후 재요청 필요

### Step 5. LDAPS 포트 리스닝 확인

```powershell
netstat -ano | findstr :636
Test-NetConnection dc1.hc-test.local -Port 636
```

성공 기준:
- 636 리스닝 확인
- TcpTestSucceeded : True

### Step 6. TLS 인증서 이름 검증 테스트

```powershell
$hostName = "dc1.hc-test.local"
$client = New-Object System.Net.Sockets.TcpClient($hostName, 636)
$ssl = New-Object System.Net.Security.SslStream($client.GetStream(), $false, ({ $true }))
$ssl.AuthenticateAsClient($hostName)
$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($ssl.RemoteCertificate)
$cert | Select-Object Subject, DNSNameList, NotAfter, Thumbprint
$ssl.Close(); $client.Close()
```

성공 기준:
- 출력 인증서 Subject 또는 DNSNameList에 dc1.hc-test.local 포함

### Step 7. Root CA 내보내기 및 지문 확인

```powershell
New-Item -ItemType Directory -Path C:\temp -Force | Out-Null

$caCert = Get-ChildItem Cert:\LocalMachine\CA |
  Sort-Object NotAfter -Descending |
  Select-Object -First 1

Export-Certificate -Cert $caCert -FilePath C:\temp\RootCA.cer -Type CERT -Force

$cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2("C:\temp\RootCA.cer")
$cert | Select-Object Subject, Issuer, Thumbprint, NotAfter,
  @{N='SigAlg';E={$_.SignatureAlgorithm.FriendlyName}},
  @{N='KeySize';E={$_.PublicKey.Key.KeySize}}
```

설명:
- Whatap 서버 truststore 등록 전, 배포할 RootCA 파일 유효성 확인
- 인증서 생성 정책(서명 알고리즘/키 길이)은 Windows AD CS에서만 관리

### Step 8. 결과 체크리스트

- [ ] dc1.hc-test.local DNS 조회 정상
- [ ] DC 인증서에 Server Authentication EKU 존재
- [ ] DC 인증서 CN 또는 SAN에 dc1.hc-test.local 포함
- [ ] TCP 636 리스닝/연결 정상
- [ ] RootCA.cer 내보내기 및 지문 확인 완료
- [ ] RootCA가 SHA256 이상, RSA 2048 이상 정책 충족

## 9) Whatap 측 작업 문서

Whatap 서버에서 수행할 작업은 아래 문서로 분리했습니다.

- whatap-server-settings.md

## 10) 빠른 결론

- DC1: 서버 이름(변경 가능)
- hc-test.local: AD 도메인 이름(요구사항상 고정)
- 따라서 질문하신 부분의 정답은 다음과 같습니다.
  - Rename-Computer의 NewName에는 DC1 같은 "호스트명"을 넣는다.
  - hc-test.local은 Install-ADDSForest의 DomainName에 넣는다.
