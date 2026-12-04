# yubikey-batch-signing

Sign hundreds of `.exe` / `.dll` / `.pyd` files with a code signing certificate on a YubiKey (or another smart card) and type the PIN a handful of times instead of once per file.

[한국어 설명은 아래에 있습니다.](#한국어)

## Why we wrote this

Windows Smart App Control blocks native files that are unsigned and have no reputation. In December 2026 it blocked our own Python development environment: `c2pa_c.dll`, then the PyTorch DLLs, then more. Fixing it one file at a time meant one PIN prompt per file.

`signtool` accepts many files in one call, so the PIN is asked once per call. A YubiKey, however, can drop the session after about 30 signatures in a single call (`SignerSign() failed 0x8010001f`). This script signs in small batches, skips files that are already validly signed, and checks every result at the end.

In our case: 121 files, 5 PIN prompts, then one re-run with `-BatchSize 4` for 8 files that failed (large PyTorch DLLs).

## Requirements

- Windows 10/11, PowerShell 5.1 or later
- `signtool.exe` from the Windows SDK (Signing Tools)
- A code signing certificate whose private key stays on the token. With the YubiKey minidriver or the vendor's CSP, the certificate appears in `Cert:\CurrentUser\My`.

## Usage

Find the thumbprint:

```powershell
Get-ChildItem Cert:\CurrentUser\My -CodeSigningCert | Format-List Subject, Thumbprint, NotAfter
```

See what would be signed (signs nothing):

```powershell
powershell -ExecutionPolicy Bypass -File .\sign-batch.ps1 -Path "C:\path\to\folder" -Thumbprint <THUMBPRINT> -DryRun
```

Sign:

```powershell
powershell -ExecutionPolicy Bypass -File .\sign-batch.ps1 -Path "C:\path\to\folder" -Thumbprint <THUMBPRINT>
```

If some files fail with `0x8010001f`, run the same command again with `-BatchSize 4`. Files that are already signed are skipped.

Exit code `0` means every file ended up signed with your certificate and timestamped. `1` means something failed; the script prints the list.

## Notes

- The PIN is never stored or passed by the script. Windows asks for it in its own dialog. If the dialog does not appear, look behind the PowerShell window.
- Files that already carry a valid signature from someone else (Microsoft, Python.org, ...) are left alone.
- Every signature gets an RFC 3161 timestamp, so it stays valid after the certificate expires.
- Re-installing or upgrading a package with `pip` replaces its files and removes your signature. Run the script again afterwards.
- Signing third-party binaries with your certificate means you vouch for them on your machine. Only sign what you trust.
- Smart App Control accepted our ECC (P-384) certificate. Enterprise App Control signer rules may expect RSA; check your environment.

## License

MIT. Timelimit Inc. — https://tlimit.co.kr

---

## 한국어

YubiKey 같은 하드웨어 토큰에 든 코드서명 인증서로 `.exe`, `.dll`, `.pyd` 파일 수백 개를 서명하는 스크립트입니다. PIN을 파일마다 넣지 않고 25개 묶음마다 한 번만 넣습니다.

Windows 스마트 앱 컨트롤은 서명되지 않은 네이티브 파일을 실행하지 못하게 막습니다. 2026년 12월에 저희 개발 환경도 막혔습니다. 처음에는 `c2pa_c.dll`, 그다음에는 PyTorch DLL이 막혔습니다. 파일을 하나씩 서명하면 PIN도 파일마다 넣어야 했습니다.

`signtool`은 한 번에 여러 파일을 서명할 수 있습니다. 다만 YubiKey는 한 번에 30개쯤 서명하면 연결이 끊깁니다(`0x8010001f`). 그래서 이 스크립트는 작은 묶음으로 나눠 서명하고, 이미 정상 서명된 파일은 건너뛰고, 끝나면 모든 파일을 다시 확인합니다.

저희는 파일 121개를 PIN 5번으로 서명했습니다. 용량이 큰 PyTorch DLL 8개는 실패해서 `-BatchSize 4`로 한 번 더 돌렸습니다.

사용법은 위 영문 Usage를 따르시면 됩니다. PIN은 스크립트가 저장하거나 전달하지 않고, Windows 창에 직접 입력합니다.
