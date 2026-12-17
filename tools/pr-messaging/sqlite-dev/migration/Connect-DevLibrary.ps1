$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -ne 'WES-VIDEOEDITOR' -or [Security.Principal.WindowsIdentity]::GetCurrent().Name -ne 'WES-VIDEOEDITOR\IRAMa'){throw 'Context'}
$c=Get-Item Cert:\CurrentUser\My\ABD11FF01B4D13CDEAAE31FED2CD2E0F4E771903
$sha=$c.GetCertHash('SHA256')
if([Convert]::ToHexString($sha) -ne '2B8CBF77398B9AC739EAD49C93527C744AA65179EFE786DAF4671C6CB7F7FFF2'){throw 'Certificate mismatch'}
$tid='e9b285d2-82d6-44d2-ade3-1ab65cfdef24'
$app='00ac3e8f-1bb4-47a5-9828-748107516b74'
$url="https://login.microsoftonline.com/$tid/oauth2/v2.0/token"
function ConvertTo-UrlBase64([byte[]]$data){[Convert]::ToBase64String($data).TrimEnd('=').Replace('+','-').Replace('/','_')}
function ConvertTo-EncodedJson($o){ConvertTo-UrlBase64 ([Text.Encoding]::UTF8.GetBytes(($o|ConvertTo-Json -Compress)))}
$t=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$a=(ConvertTo-EncodedJson @{alg='PS256';typ='JWT';'x5t#S256'=(ConvertTo-UrlBase64 $sha)})+'.'+(ConvertTo-EncodedJson @{aud=$url;iss=$app;sub=$app;jti=[guid]::NewGuid().ToString();nbf=$t-15;iat=$t;exp=$t+240})
$key=[Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPrivateKey($c)
try{$sig=$key.SignData([Text.Encoding]::ASCII.GetBytes($a),'SHA256',[Security.Cryptography.RSASignaturePadding]::Pss)}finally{$key.Dispose()}
$token=Invoke-RestMethod -Uri $url -Method Post -MaximumRedirection 0 -SkipHttpErrorCheck -Body @{client_id=$app;scope='https://graph.microsoft.com/.default';grant_type='client_credentials';client_assertion_type='urn:ietf:params:oauth:client-assertion-type:jwt-bearer';client_assertion=$a+'.'+(ConvertTo-UrlBase64 $sig)}
if(!$token.access_token){$token.error; $token.error_codes;exit 1}
$tokenPart=$token.access_token.Split('.')[1].Replace('-','+').Replace('_','/')
$claims=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($tokenPart.PadRight([int]([math]::Ceiling($tokenPart.Length/4)*4),'=')))|ConvertFrom-Json

if(@($claims.roles).Count -ne 1 -or $claims.roles[0] -cne 'Lists.SelectedOperations.Selected'){throw 'Unexpected scope'}
$base='https://graph.microsoft.com/v1.0/sites/lifeisanadventure.sharepoint.com,58c960e2-140a-4864-8e6c-7d6e21cfad3c,42cc25d9-27fe-4f07-accb-ded05ec47eee/lists/8aaf3a7e-1749-4426-9c53-ac72211b12a4'
$headers=@{Authorization='Bearer '+$token.access_token}
$r=Invoke-RestMethod -Uri ($base+'?$select=id,displayName') -Headers $headers -SkipHttpErrorCheck -MaximumRedirection 0 -StatusCodeVariable status

if($status -ne 200 -or $r.id -ne '8aaf3a7e-1749-4426-9c53-ac72211b12a4' -or $claims.tid -ne $tid -or $claims.appid -ne $app){throw 'Target check failed'}
$control=$base.Replace($r.id,'ab9fedca-001d-4cc9-b244-d9c3be5a27d3')+'/drive/root:/Office%20Admin/Dispatcher%20DEV%20Restore%20a574b4c5a460?$select=id'
$cr=Invoke-RestMethod -Uri $control -Headers $headers -SkipHttpErrorCheck -MaximumRedirection 0 -StatusCodeVariable cs

if($cs -ne 403){throw 'No definitive denial'}
$drive='https://graph.microsoft.com/v1.0/drives/b!4mDJWAoUZEiObH1uIc-tPNklzEL-JwdPrMve0F7Efu5-Oq-KSRcmRJxTrHIhGxKk'
$root=Invoke-RestMethod -Uri ($drive+'/root?$select=id,name,webUrl') -Headers $headers -SkipHttpErrorCheck -MaximumRedirection 0 -StatusCodeVariable rs

if($rs -ne 200 -or [uri]::UnescapeDataString($root.webUrl).TrimEnd('/') -ne 'https://lifeisanadventure.sharepoint.com/sites/SellYourHome/Dispatcher BAckups Dev'){throw 'Drive root mismatch'}
