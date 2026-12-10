Set-StrictMode -Version 3.0
$ErrorActionPreference = 'stop'

function ConvertFrom-VSYear {
    <#
    .SYNOPSIS
        Returns a Visual Studio major version number from a Visual Studio year version number.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param (
        # The year to convert, eg 2022 for Visual Studio 2022.
        [Parameter (Mandatory, ValueFromPipeline)]
        [int] $VersionYear
    )
    process {
        switch ($VersionYear) {
            2003 { '7' }
            2005 { '8' }
            2008 { '9' }
            2010 { '10' }
            2012 { '11' }
            2013 { '12' }
            2015 { '14' }
            2017 { '15' }
            2019 { '16' }
            2022 { '17' }
            2026 { '18' }
            default { throw "Visual Studio VersionYear '$_' is unknown." }
        }
    }
}


function ConvertTo-VSYear {
    <#
    .SYNOPSIS
        Returns a Visual Studio year version number from a Visual Studio major version number.
    #>
    [OutputType([int])]
    [CmdletBinding()]
    param (
        # The version to convert, eg 17 for Visual Studio 2022.
        [Parameter (Mandatory, ValueFromPipeline)]
        [string] $SkuVersion
    )
    process {
        $majorVersion = $SkuVersion.Split('.')[0]
        switch ($majorVersion) {
            '7' { 2003 }
            '8' { 2005 }
            '9' { 2008 }
            '10' { 2010 }
            '11' { 2012 }
            '12' { 2013 }
            '14' { 2015 }
            '15' { 2017 }
            '16' { 2019 }
            '17' { 2022 }
            '18' { 2026 }
            default { throw "Visual Studio Major Version '$_' is unknown." }
        }
    }
}


function Get-VisualStudio {
    <#
    .SYNOPSIS
        Returns an object with the InstallationPath, SkuName, and SkuVersion of installed Visual Studio (not code)
        instances.

    .OUTPUTS
        An object with following members:
        - InstallationPath (fully resolved installation path as string)
        - SkuName (string of the form "Enterprise" or "Community" or "Professional")
        - SkuVersion (major.minor.revision.build)
        - InstanceID (a hash number)
    #>
    [Alias("Get-VisualStudio")]
    [CmdletBinding()]
    param (
        # string of the form "Enterprise" or "Community" or "Professional"
        [Parameter (Position = 0)]
        [string] $SkuName,

        # Visual Studio version of the form major.minor.revision.build.  eg 17.4.33213.308; major version 17 is
        # VS2022.  Only the major is actually used though.
        [Parameter (Position = 1)]
        [string] $SkuVersion,

        # only fetch info about the latest one installed given the above filters.
        [switch] $OnlyLatest,

        # by default installs (and uninstalls) that are pending reboot are hidden. "IncludeIncomplete" changes that.
        [switch] $IncludeIncomplete,

        # by default BuildTools are left out if SkuName is not set to BuildTools.  Use this to include BuildTools
        [switch] $IncludeAllSkus
    )
    [int]$majorVersion = $null
    if ($SkuVersion) {
        $majorVersion = [int]$SkuVersion.Split('.')[0]
    }

    $param = @(
        if ($IncludeIncomplete) {
            "-all"
        }
        if ($SkuName) {
            "-products", "Microsoft.VisualStudio.Product.$SkuName"
        } elseif ($IncludeAllSkus) {
            "-products", "*"
        }
        if ($majorVersion) {
            "-version", "[$majorVersion.0,$($majorVersion+1).0)"
        }
        if ($OnlyLatest) { "-latest" }
    )

    $vsInfos = & "$(Get-VSInstallerDirectory)\vswhere.exe" @param -format json | ConvertFrom-Json
    $vsInfos | foreach-object {
        [PSCustomObject]@{
            SkuName = $_.ProductId -split [Regex]::Escape('.') | select-object -last 1
            SkuVersion = $_.installationVersion
            InstallationPath = $_.installationPath
            InstanceID = $_.instanceId
        }
    }
}


function Install-VisualStudio {
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PScustomObject])]
    param (
        # string of the form "Enterprise" or "Community" or "Professional"
        [Parameter(Position = 0, Mandatory, ValueFromPipelineByPropertyName)]
        [string] $SkuName,

        # Visual Studio version of the form major.minor.revision.build.  eg 17.4.33213.308; major version 17 is
        # VS2022.  Only the major is actually used though.
        [Parameter(Position = 1, Mandatory, ValueFromPipelineByPropertyName)]
        [string] $SkuVersion,

        # Fail if missing.  Otherwise missing installs are a warning.
        [switch] $DoFailIfMissing
    )
    begin {
        if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
            throw "Chocolatey command 'choco' not found. Chocolatey is required for 'Install-VisualStudio'."
        }
    }
    process {
        if (-not $SkuName) {
            $SkuName = 'Community'
        }

        if ($SkuName -notin 'Community', 'BuildTools') {
            Write-Error 'Only "Community" and "BuildTools" are supported'
            exit
        }

        $vsChocoName = "visualstudio$(ConvertTo-VSYear $SkuVersion)$SkuName"
        $vsPackageParameters = '--quiet'
        
        (& choco install $vsChocoName --package-parameters $vsPackageParameters -y) | Write-Verbose
        # import the module manually just in case this is a fresh chocolatey install
        Import-Module "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1"; Update-SessionEnvironment
    }
}


function Uninstall-VisualStudio {
    <#
    .SYNOPSIS
        Uninstall the given Visual Studio.
    .OUTPUTS
        A PSCustomObject with members SkuName, SkuVersion, InstallationPath, ExitCode, RebootRequired 
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PScustomObject])]
    param (
        # string of the form "Enterprise" or "Community" or "Professional"
        [Parameter(Position = 0, ValueFromPipelineByPropertyName)]
        [string] $SkuName,

        # Visual Studio version of the form major.minor.revision.build.  eg 17.4.33213.308; major version 17 is
        # VS2022.  Only the major is actually used though.
        [Parameter(Position = 1, ValueFromPipelineByPropertyName)]
        [string] $SkuVersion,

        # Fail if missing.  Otherwise missing installs are a warning.
        [switch] $DoFailIfMissing
    )
    begin {
        $vsWhere = Join-Path (Get-VSInstallerDirectory) 'vswhere.exe'
        $vsInstaller = Join-Path (Get-VSInstallerDirectory) 'setup.exe'

        if (-not (Test-Path -LiteralPath $vsWhere)) {
            throw "vswhere.exe not found at '$vsWhere'."
        }
        if (-not (Test-Path -LiteralPath $vsInstaller)) {
            throw "Visual Studio Installer not found at '$vsInstaller'."
        }

        $vsInfoJson = & $vsWhere -all -format json
        if ($LASTEXITCODE -ne 0) {
            throw "vswhere.exe failed with exit code $LASTEXITCODE."
        }

        $instances = @()
        if ($vsInfoJson) {
            $vsInfo = $vsInfoJson | ConvertFrom-Json
            if ($null -ne $vsInfo) {
                $instances = @($vsInfo)
            }
        }
    }
    process {
        $matchingInstances = $instances | Where-Object {
            $productId = $_.productId
            $version = $_.catalog.productDisplayVersion
            if (-not $version) {
                $version = $_.installationVersion
            }

            $skuOk = [string]::IsNullOrWhiteSpace($SkuName) -or
                ($productId -eq "Microsoft.VisualStudio.Product.$SkuName")

            $verOk = [string]::IsNullOrWhiteSpace($SkuVersion) -or
                ($version -eq $SkuVersion) -or
                ($version -like "$SkuVersion.*")

            $skuOk -and $verOk
        }

        if (-not $matchingInstances) {
            $missingVsMessage = "No Visual Studio instance matched SkuName='$SkuName', SkuVersion='$SkuVersion'."
            if ($DoFailIfMissing) {
                Write-Error $missingVsMessage
            } else {
                Write-Warning $missingVsMessage
            }
            return
        }
        $matchingInstancesCount = $matchingInstances | Measure-Object | Select-Object -ExpandProperty Count
        if ($matchingInstancesCount -gt 1) {
            $summary = ($matchingInstances | ForEach-Object {
                "$($_.productId) ($($_.installationVersion)) @ $($_.installationPath)"
            }) -join '; '
            Write-Error "Multiple instances matched ($summary). Narrow SkuName/SkuVersion."
            return
        }

        $target = $matchingInstances[0]
        $installPath = $target.installationPath
        $description = "$($target.displayName) ($($target.installationVersion)) [$installPath]"

        if (-not $PSCmdlet.ShouldProcess($description, 'Uninstall Visual Studio')) {
            return
        }

        $argList = @(
            'uninstall'
            '--installPath', "`"$installPath`""
            '--quiet'
            '--norestart'
        )

        # can't just & because it will run in the background.
        $proc = Start-Process -FilePath $vsInstaller -ArgumentList $argList -Wait -PassThru

        # 0 = success, 3010 = success (reboot required)
        if ($proc.ExitCode -notin 0, 3010) {
            Write-Error "Uninstall failed for $description with exit code $($proc.ExitCode)."
            return
        }

        [PSCustomObject]@{
            SkuName = $SkuName
            SkuVersion = $target.installationVersion
            InstallationPath = $installPath
            ExitCode = $proc.ExitCode
            RebootRequired = ($proc.ExitCode -eq 3010)
        }
    }
}



function Get-VsixInstalled {
    <#
    .SYNOPSIS
     Get all VSIX extensions installed for the given VS install.
    #>
    [CmdletBinding()]
    param (
        # Visual Studio (not code) product name. Will pick latest VS installed if not provided.
        [Parameter (Position = 0, ValueFromPipelineByPropertyName)]
        [string] $SkuName,

        # Visual Studio (not code) product version. Will pick latest VS installed if not provided.
        [Parameter (Position = 1, ValueFromPipelineByPropertyName)]
        [string] $SkuVersion,

        # Installation path of Visual Studio. Will pick latest VS installed if not provided.
        [Parameter (Position = 2, ValueFromPipelineByPropertyName)]
        [IO.DirectoryInfo] $VSInstallationPath,

        # Override the vsixinstaller.exe path. Will use the vsixinstaller.exe within VSInstallationPath if not
        # provided.
        [Parameter (Position = 3, ValueFromPipelineByPropertyName)]
        [IO.FileInfo] $VsixInstallerPath,

        # True if VSIXInstaller.exe operations should use the '/admin' mode which is for all users.
        [switch] $AsAdmin
    )
    process {
        Initialize-VisualStudioInfo ([ref]$SkuName) ([ref]$SkuVersion) ([ref]$VSInstallationPath)
        Initialize-VsixInstallerPath $VSInstallationPath ([ref]$VsixInstallerPath)

        Write-Verbose "Running dummy-extension-uninstall to get the installed extension list for VS '$skuName' version '$skuVersion'..."

        # expect failure.
        $vsixLog = $null
        try {
            Invoke-VsixInstaller $VsixInstallerPath -UninstallVsixID NoSuchExtension -SkuName $SkuName -SkuVersion $SkuVersion -AsAdmin:$AsAdmin | Out-Null
        } catch [VsixCommandLineException] {
            $vsixLog = $_.Exception.LogContent
        }

        Write-Verbose "Reading list of installed vsixmanifest files..."
        $manifestPaths = $vsixLog |
            Select-String -AllMatches "($([Regex]::Escape("$VSInstallationPath\Common7\IDE\")).*\.vsixmanifest)" |
            ForEach-Object { $_.Matches.Groups[1].Value }

        if (-not $manifestPaths) {
            throw "No installed manifests found for sku name '$SkuName', version '$SkuVersion', installation path '$VSInstallationPath'."
        }

        Write-Verbose "Reading all installed vsixmanifest files to find VsixIDs..."
        $manifestPaths | Foreach-Object {
            [xml]$xml = Get-Content $_
            # there are two known manifest file formats, one with member "vsix" and one with member "packagemanifest"
            if ($xml | Get-Member Vsix) {
                [PSCustomObject]@{
                    ManifestPath = $_
                    VsixID = $xml.Vsix.Identifier.Id
                    VsixVersion = $xml.Vsix.Identifier.Version
                }
            } elseif ($xml | Get-Member PackageManifest) {
                [PSCustomObject]@{
                    ManifestPath = $_
                    VsixID = $xml.PackageManifest.Metadata.Identity.Id
                    VsixVersion = $xml.PackageManifest.Metadata.Identity.Version
                }
            } else {
                throw "Unexpected XML format in file '$_'"
            }
        }
        Write-Verbose "Done '$( $MyInvocation.MyCommand )'."
    }
}


function Test-VsixInstalled {
    <#
    .SYNOPSIS
     Test if a given VSIX package is installed by ID and Version
    #>
    [CmdletBinding (DefaultParameterSetName = 'ByName')]
    param (
        # Canonical Publisher.ExtensionName to uninstall
        [Parameter (Position = 0, Mandatory, ValueFromPipelineByPropertyName, ParameterSetName = 'ByName')]
        [string[]] $FullVsixName,

        # Canonical ID of the extension to uninstall.
        [Parameter (Position = 0, Mandatory, ValueFromPipelineByPropertyName, ParameterSetName = 'ByVsixID')]
        [string[]] $VsixId,

        # Version of the vsix to test.  Optional.  Cannot be supplied when calling in array-mode.
        [Parameter (Position = 1, ValueFromPipelineByPropertyName)]
        [string] $VsixVersion,

        # Visual Studio (not code) product name, eg 'Enterprise' or 'Community'. Will pick latest VS installed if not provided.
        [Parameter (Position = 2)]
        [string] $SkuName,

        # Visual Studio (not code) product version. Will pick latest VS installed if not provided.
        [Parameter (Position = 3)]
        [string] $SkuVersion,

        # Installation path of Visual Studio. Will pick latest VS installed if not provided.
        [Parameter (Position = 4)]
        [IO.DirectoryInfo] $VSInstallationPath,

        # Override the vsixinstaller.exe path.  Will use the one within $VSInstallationPath if not provided.
        [Parameter (Position = 5)]
        [IO.FileInfo] $VsixInstallerPath,

        # True if VSIXInstaller.exe operations should use the '/admin' mode which is for all-users.
        [switch] $AsAdmin
    )
    begin {
        Initialize-VisualStudioInfo ([ref]$SkuName) ([ref]$SkuVersion) ([ref]$VSInstallationPath)
        $script:installedVsixList = Get-VsixInstalled $SkuName $SkuVersion $VSInstallationPath $VsixInstallerPath -AsAdmin:$AsAdmin
    }
    process {
        # $VsixID and $FullVsixName are both arrays for convenience in calling array-style in both piping and non-piping modes
        Initialize-VsixID $FullVsixName $SkuName ([ref]$VsixId)
        $VsixID | ForEach-Object {
            Test-VsixInstalledByList $_ $VsixVersion $script:installedVsixList
        }
        # bizarre powershell behavior: if $VsixID is not passed as a parameter, it will continue with same value
        # from previous process run. So we must clear it so that Initialize-VsixID won't be confused.
        $VsixID = $null
    }
}


function Get-VsixMarketplaceInfo {
    <#
    .SYNOPSIS
     Fetch info about an extension from the MS VS Extension Marketplace.  Note this uses rate-limited undocumented
     APIs so may be unreliable.

    .OUTPUTS
     Objects with the following members: PublisherName, ExtensionName, LatestVsixVersion, GalleryExtensionId,
     VsixID
    #>
    [CmdletBinding()]
    param (
        # Extension name of the form "PublisherName.ExtensionName". eg
        # "ProBITools.MicrosoftAnalysisServicesModelingProjects2022"
        [Parameter (Position = 0, Mandatory, ValueFromPipeline)]
        [string] $FullVsixName,

        # Visual Studio SKU name, eg "Enterprise" or "Community" or "Professional". Note that some VSIX extensions are
        # bad at publishing this value so it may need to be skipped some times. Will request for all SKUs if not provided.
        [Parameter (Position = 1)]
        [string] $SkuName
    )
    process {
        $publisherName = $FullVsixName.Split('.')[0]
        $extensionName = $FullVsixName.Split('.')[1]
        $galleryExtensionId = $null
        $vsixID = $null
        $latestVsixVersion = $null

        Write-Verbose "Fetching info about '$FullVsixName' from undocumented extensionquery API"
        $marketplaceQuery = @{
            "filters" = @(@{
                "criteria" = @(
                    if ($SkuName) { @{
                        "filterType" = 8 #Target
                        "value" = "Microsoft.VisualStudio.$SkuName"
                    } }
                    @{
                        "filterType" = 7 #ExtensionName
                        "value" = $FullVsixName #eg "ProBITools.MicrosoftAnalysisServicesModelingProjects2022"
                    }
                )
            })
            flags = 1 #include_versions
        } | ConvertTo-Json -Depth 99

        #sometimes fails to return because rate-limiting.
        $response = Invoke-RestMethod `
            -Method Post `
            -Uri https://marketplace.visualstudio.com/_apis/public/gallery/extensionquery?api-version=7.2-preview `
            -ContentType application/json `
            -Body $marketplaceQuery

        if ($response.results[0].extensions.count) {
            $vsixApiResult = $response.results[0].extensions[0]
            $publisherName = $vsixApiResult.publisher.publisherName
            $galleryExtensionId = $vsixApiResult.extensionId
            $latestVsixVersion = $vsixApiResult.versions | where-object flags -eq validated | select-object -First 1 -ExpandProperty Version
        } else {
            #extension was not found, but it could just be because the SkuName was not properly tagged on the Vsix.
            Write-Warning "API request for '$FullVsixName' returned no extensions for SKU '$SkuName'."
        }

        $FullVsixName = "$publisherName.$extensionName"

        Write-Verbose "Fetching info about '$FullVsixName' from marketplace.visualstudio.com via scraping."
        $page = Invoke-WebRequest https://marketplace.visualstudio.com/items?itemName=$FullVsixName -UseBasicParsing #must use basic parsing because built-in parser hangs on this page.
        try {
            # using old-school COM HTML parser
            $normalHTML = New-Object -Com "HTMLFile"
            # have to invoke it through reflection because it's extremely fussy about the format of the argument.
            [System.__ComObject].InvokeMember(
                'write',
                [System.Reflection.BindingFlags]::InvokeMethod,
                $null,
                $normalHTML,
                [object[]]@($page.Content)
            ) | Out-Null

            $vsixScrapeResult = $normalHTML.scripts |
                Where-Object { $_.className -eq 'jiContent' -and $_.type -eq 'application/json' } |
                ForEach-Object { $_.text | ConvertFrom-Json }

            if ($vsixScrapeResult) {
                $vsixID = $vsixScrapeResult.VsixId
                $publisherName = $vsixScrapeResult.Resources.PublisherName
                $extensionName = $vsixScrapeResult.Resources.ExtensionName
                if (-not $latestVsixVersion) {
                    $latestVsixVersion = $vsixScrapeResult.Versions | Select-Object -ExpandProperty version -First 1
                }
            } else {
                Write-Warning "Scrape request for '$FullVsixName' failed."
            }
        } catch {
            # scraping is inherently unreliable so warn on failure
            Write-Warning "Could not scrape extension page for VSIX id. Error: $_"
        }

        Write-Verbose "Done '$( $MyInvocation.MyCommand )'"
        [PSCustomObject]@{
            PublisherName = $publisherName
            ExtensionName = $extensionName
            LatestVsixVersion = $latestVsixVersion
            GalleryExtensionId = $galleryExtensionId
            VsixID = $vsixID
        }
    }
}


function Install-Vsix {
    <#
    .SYNOPSIS
     Updates the given vsix extension for the given VS SKU. Will install the VS extension if not installed already.
    #>
    [CmdletBinding()]
    param (
        # Full vsix name to install. Accepts array but also pipeline for convenience. Must be called in pipeline
        # format if you are loading multiple vsix files with different versions.
        [Parameter (Position = 0, Mandatory, ValueFromPipelineByPropertyName)]
        [string[]] $FullVsixName,

        # Version to install.  If not provided, will do latest.
        [Parameter (Position = 1, ValueFromPipelineByPropertyName)]
        [string] $VsixVersion,

        # The VS Sku to install into, eg 'Community'.  'BuildTools' is not an option.  If not provided, will use
        # latest VS.
        [Parameter (Position = 2)]
        [string] $SkuName,

        # SkuVersion of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 3)]
        [string] $SkuVersion,

        # VSInstallationPath of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 4)]
        [IO.DirectoryInfo] $VSInstallationPath,

        # Override path of VSIXInstaller.exe. Will use value from within VSInstallationPath if not provided.
        [Parameter (Position = 5)]
        [IO.FileInfo] $VsixInstallerPath,

        # True if VSIXInstaller.exe operations should use the '/admin' mode which is for all users.
        [switch] $AsAdmin,

        # True if VSIXInstaller.exe operations should use the '/force' mode.
        [switch] $Force
    )
    begin {
        Initialize-VisualStudioInfo ([ref]$SkuName) ([ref]$SkuVersion) ([ref]$VSInstallationPath)
        $script:installedVsixList = Get-VsixInstalled $SkuName $SkuVersion $VSInstallationPath $VsixInstallerPath -AsAdmin:$AsAdmin
    }
    process {
        $FullVsixName | ForEach-Object {
            $info = Get-VsixMarketplaceInfo $_ $SkuName
            if (-not $VsixVersion) {
                $VsixVersion = $info.LatestVsixVersion
            }
            $isLatest = $VsixVersion -eq $info.LatestVsixVersion
            $vsixDescription = "'$_' version $($VsixVersion)$(if($isLatest){" (latest)"})"

            if (Test-VsixInstalledByList $info.VsixID $VsixVersion $script:installedVsixList) {
                Write-Warning "$vsixDescription is already installed on VS '$SkuName' version '$SkuVersion'"
            } else {
                Write-Verbose "$vsixDescription is not installed on VS '$SkuName' version '$SkuVersion'. Installing..."
                Invoke-VsixUrl $info.PublisherName $info.ExtensionName $info.LatestVsixVersion $SkuName $SkuVersion $VSInstallationPath $VsixInstallerPath -AsAdmin:$AsAdmin -Force:$Force
            }
        }
    }
}


function Uninstall-Vsix {
    <#
    .SYNOPSIS
     Uninstall the given VSIX from the given VS sku.
    #>
    [CmdletBinding (DefaultParameterSetName = 'ByName')]
    param (
        # Canonical Publisher.ExtensionName to uninstall
        [Parameter (Position = 0, Mandatory, ValueFromPipeline, ParameterSetName = 'ByName')]
        [string[]] $FullVsixName,

        # Canonical ID of the extension to uninstall
        [Parameter (Position = 0, Mandatory, ValueFromPipeline, ParameterSetName = 'ByVsixID')]
        [string[]] $VsixID,

        # SkuName of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 1)]
        [string] $SkuName,

        # SkuVersion of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 2)]
        [string] $SkuVersion,

        # VSInstallationPath of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 3)]
        [IO.DirectoryInfo] $VSInstallationPath,

        # Option to override path of VSIXInstaller.exe that will be calculated from above VSInstallationPath
        [Parameter (Position = 4)]
        [IO.FileInfo] $VsixInstallerPath,

        # True if VSIXInstaller.exe operations should use the '/admin' mode which is for all users.
        [switch] $AsAdmin
    )
    begin {
        Initialize-VisualStudioInfo ([ref]$SkuName) ([ref]$SkuVersion) ([ref]$VSInstallationPath)
        Initialize-VsixInstallerPath $VSInstallationPath ([ref]$VsixInstallerPath)
        $installedVsixList = Get-VsixInstalled $SkuName $SkuVersion $VSInstallationPath $VsixInstallerPath -AsAdmin:$AsAdmin
    }
    process {
        # $VsixID and $FullVsixName are both arrays for convenience in calling array-style in both piping and non-piping modes
        Initialize-VsixID $FullVsixName $SkuName ([ref]$VsixID)

        $VsixID | ForEach-Object {
            $isVsixInstalled = Test-VsixInstalledByList $_ -InstalledVsixList $installedVsixList
            if ($isVsixInstalled) {
                "Uninstalling vsix '$_' from VS $skuName $skuVersion..."
                try {
                    Invoke-VsixInstaller $VsixInstallerPath -UninstallVsixID $_ -SkuName $skuName -SkuVersion $SkuVersion -AsAdmin:$AsAdmin | Out-Null
                } catch [VsixCommandLineException] {
                    Write-Verbose $_.Exception.LogContent
                    throw
                }
            } else {
                Write-Warning "vsix '$_' was already uninstalled from VS $skuName $skuVersion."
            }
        }

        # bizarre powershell behavior: if $VsixID is not passed as a parameter, it will continue with same value
        # from previous process run. So we must clear it so that Initialize-VsixID won't be confused.
        $VsixID = $null

        Write-Verbose "Done '$( $MyInvocation.MyCommand )'."
    }
}


function Invoke-VsixUrl {
    <#
    .SYNOPSIS
     Download and install the given VSIX into the given VS sku regardless of whether it has been installed already.
     For more intelligent behavior, use Install-Vsix.
    #>
    [CmdletBinding()]
    param (
        # Canonical publisher name of the extension to install
        [Parameter (Position = 0, Mandatory, ValueFromPipelineByPropertyName)]
        [string] $PublisherName,

        # Canonical name of the extension to install (not including publisher name)
        [Parameter (Position = 1, Mandatory, ValueFromPipelineByPropertyName)]
        [string] $ExtensionName,

        # Extension version to install.
        [Parameter (Position = 2, Mandatory, ValueFromPipelineByPropertyName)]
        [string] $VsixVersion,

        # SkuName of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 3)]
        [string] $SkuName,

        # SkuVersion of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 4)]
        [string] $SkuVersion,

        # VSInstallationPath of Visual Studio to install into.  If not provided, will use latest VS.
        [Parameter (Position = 5)]
        [IO.DirectoryInfo] $VSInstallationPath,

        # Option to override path of VSIXInstaller.exe that will be calculated from above VSInstallationPath
        [Parameter (Position = 6)]
        [IO.FileInfo] $VsixInstallerPath,

        # True if VSIXInstaller.exe operations should use the '/admin' mode which is for all users.
        [switch] $AsAdmin,

        # True if VSIXInstaller.exe operations should use the '/force' mode.
        [switch] $Force
    )
    process {
        Initialize-VisualStudioInfo ([ref]$SkuName) ([ref]$SkuVersion) ([ref]$VSInstallationPath)
        Initialize-VsixInstallerPath $VSInstallationPath ([ref]$VsixInstallerPath)

        $extensionPublicDownloadUrl = "https://marketplace.visualstudio.com/_apis/public/gallery/publishers/$($PublisherName)/vsextensions/$($ExtensionName)/$($VsixVersion)/vspackage"
        $extensionActualDownloadUrl = $null

        # the given URL is always a redirect, so find the target.
        $request = [System.Net.WebRequest]::Create($extensionPublicDownloadUrl)
        $request.AllowAutoRedirect = $false
        $redirectResponse = $request.GetResponse()
        if ($redirectResponse.StatusCode -eq "Found") {
            $extensionActualDownloadUrl = $redirectResponse.GetResponseHeader("Location")
        } else {
            throw "$extensionPublicDownloadUrl did not return a redirect.  Aborting."
        }

        # URL is of the form https://download.microsoft.com/download/<bunchofnonsense>/actual-download-filename-here.visix
        # so get the last part of the URL for filename
        $extensionFileName = $extensionActualDownloadUrl -split '/' | Select-Object -last 1

        if ([io.path]::GetExtension($extensionFileName) -eq '.vsix') {
            $extensionFilePath = "$Env:TEMP\$extensionFileName"

            "Downloading and installing extension '$extensionFileName'..."
            try {
                # remove progress tracking because it makes file downloads incredibly slow.
                $oldProgressPreference = $ProgressPreference
                $ProgressPreference = 'SilentlyContinue'

                Invoke-WebRequest -Uri $extensionActualDownloadUrl -OutFile $extensionFilePath

                Write-Verbose "Download complete, installing into $SkuName $SkuVersion..."
                Invoke-VsixInstaller $VsixInstallerPath $extensionFilePath $SkuName $SkuVersion -AsAdmin:$AsAdmin -Force:$Force | Out-Null
            } catch [VsixCommandLineException] {
                $logContent = $_.Exception.LogContent

                # check if it only failed because of soft reboot status check. We often get good-enough partial installs with that in play.
                $isFailedBecauseSoftRebootCheck = [bool] ($logContent |
                    Select-String ([Regex]::Escape(
                         "Install Error : System.AggregateException: One or more errors occurred. ---> Microsoft.VisualStudio.Setup.CanceledByPrecheckException: Pre-check verification failed with error(s) :  SoftRebootStatusCheck.")
                    )
                )

                if ($isFailedBecauseSoftRebootCheck) {
                    Write-Warning "Install of '$ExtensionName' partially failed because of SoftRebootStatusCheck."
                } else {
                    $_.Exception.LogContent | Out-String | Write-Verbose
                    throw
                }
            } finally {
                $ProgressPreference = $oldProgressPreference
                Remove-Item $extensionFilePath
            }
        } else {
            # Some extensions like SSIS are packaged as .exes and VsixGet doesn't support that.
            throw "Unknown extension extension '$extensionFileName'."
        }
        Write-Verbose "Done '$( $MyInvocation.MyCommand )'."
    }
}


function Invoke-VsixInstaller {
    <#
    .SYNOPSIS
     Execute the given VSIX command. Writes to error if returns non-zero.  Writes log lines to output.

    .OUTPUTS
     Vsix installer log file content. Throws [VsixCommandLineException] on failure, with members Exception.Message,
     Exception.ErrorCode, Exception.LogContent.
    #>
    [CmdletBinding(DefaultParameterSetName = "Install")]
    param (
        # Path of VSIXInstaller.exe
        [Parameter (Position = 0, Mandatory)]
        [IO.FileInfo] $VsixInstallerPath,

        # Action to do.  Either the path ot the vsix file to install, or "/uninstall:<vsixid>"
        [Parameter (Position = 1, Mandatory, ValueFromPipeline, ParameterSetName = "Install")]
        [IO.FileInfo] $VsixFilePath,

        # Action to do.  Either the path ot the vsix file to install, or "/uninstall:<vsixid>"
        [Parameter (Position = 1, Mandatory, ValueFromPipeline, ParameterSetName = "Uninstall")]
        [IO.FileInfo] $UninstallVsixID,

        # SkuName of Visual Studio to install into.
        [Parameter (Position = 2, Mandatory)]
        [string] $SkuName,

        # SkuVersion of Visual Studio to install into.
        [Parameter (Position = 3, Mandatory)]
        [string] $SkuVersion,

        # True if VSIXInstaller.exe operations should use the '/admin' mode which is for all users.
        [switch] $AsAdmin,

        # Execute the action with "/force"
        [switch] $Force
    )
    process {
        $vsixLogTargetName = [IO.Path]::GetFileNameWithoutExtension($VsixFilePath)
        $actionParameter = $VsixFilePath
        if ($UninstallVsixID) {
            $actionParameter = "/uninstall:$UninstallVsixID"
            $vsixLogTargetName = "uninstall-$UninstallVsixID"
        }

        $vsixLogName = "vsix-$(Get-Date -Format yyyyMMdd-hhmmss-fff).$vsixLogTargetName.log"
        $vsixLogPath = "$env:temp\$vsixLogName"

        Write-Verbose "Invoking '$VsixInstallerPath' for action '$actionParameter' and writing out to log '$vsixLogPath' (this may take several minutes)"
        $argumentList = $actionParameter, "/logFile:$vsixLogName", "/skuName:$SkuName", "/skuVersion:$SkuVersion", '/quiet'
        if ($AsAdmin) {
            $argumentList += "/admin"
        }
        if ($Force) {
            $argumentList += "/force"
        }
        $process = Start-Process $VsixInstallerPath `
            -ArgumentList $argumentList `
            -Wait -PassThru

        Write-Verbose "Vsix installer complete. Reading log content."

        [string[]] $logContent = Get-Content $vsixLogPath
        Remove-Item $vsixLogPath

        #output content
        $logContent

        if ($process.ExitCode -ne 0) {
            throw [VsixCommandLineException]::new($process.ExitCode, "VsixInstaller.exe failed unexpectedly.", $logContent)
        }
        Write-Verbose "Done '$( $MyInvocation.MyCommand )'."
    }
}


function Test-BuildToolsMsBuildComponent {
    <#
    .SYNOPSIS
     Test if a given MSBuild Component is present
    #>
    [CmdletBinding()]
    param (
        # a relative path from $env:ProgramFiles\Microsoft Visual Studio\<versionyear>\<skuname>\MSBuild\
        [Parameter (Position = 0, Mandatory, ValueFromPipeline)]
        [string] $ComponentTargetFileRelativePath,

        # if not provided, will just search all. vs2022 = 17
        [Parameter (Position = 1)]
        [string] $SkuVersion
    )
    process {
        $vs = Get-VisualStudio -SkuName BuildTools -SkuVersion $SkuVersion -OnlyLatest
        if (-not $vs) {
            throw "Requested buildtools install not found."
        }

        Test-Path "$($vs.InstallationPath)\msbuild\$ComponentTargetFileRelativePath"
    }
}


function Copy-BuildToolsMsBuildComponent {
    <#
    .SYNOPSIS
     Copy msbuild extensions from the given VS install to the MSBuild install for the same major version. Mostly
     exists as a helper for Install-BuildToolsMsBuildComponent
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param (
        # a relative path from $env:ProgramFiles\Microsoft Visual Studio\<versionyear>\<skuname>\MSBuild\
        [Parameter (Position = 0, Mandatory, ValueFromPipeline)]
        [string] $ComponentTargetFileRelativePath,

        # the source SKU to copy from, should be "Community" or "Professional" or "Enterprise"
        [Parameter (Position = 1)]
        [string] $SourceSkuName,

        # if not provided, will just search all. vs2022 = 17
        [Parameter (Position = 2)]
        [string] $SkuVersion
    )
    process {
        $targetVs = Get-VisualStudio -SkuName BuildTools -SkuVersion $SkuVersion -OnlyLatest
        if (-not $targetVs) {
            throw "Requested buildtools install not found."
        }
        Write-Verbose "Found BuildTools $($targetVs.SkuVersion) at '$($targetVs.Installationpath)'"
        $sourceVs = Get-VisualStudio -SkuName $SourceSkuName -SkuVersion $SkuVersion -OnlyLatest
        if (-not $sourceVs) {
            throw "Found no corresponding non-buildtools version of VS for BuildTools $($targetVs.SkuVersion)."
        }

        $ComponentDirRelativePath = "MSBuild\" +
            ($ComponentTargetFileRelativePath | Split-FilesystemPathSeparator -RemoveCurrentDirDot | Select-Object -First 1)

        mkdir -force "$($targetVs.Installationpath)\$ComponentDirRelativePath" | Out-Null
        "Copying '$($sourceVs.Installationpath)\$ComponentDirRelativePath' to '$($targetVs.Installationpath)\$ComponentDirRelativePath' ..."
        Copy-Item "$($sourceVs.Installationpath)\$ComponentDirRelativePath\*" "$($targetVs.Installationpath)\$ComponentDirRelativePath" -Recurse -Force
    }
}


function Install-BuildToolsMsBuildComponent {
    <#
    .SYNOPSIS
        Installs extensions and then copies msbuild extensions from the given VS install to the BuildTools/MSBuild
        install for the same major version.

    .DESCRIPTION
        This function is a hack/workaround for the fact that vsix extensions cannot be installed into VS BuildTools.
        It (optionally, default false) tests if the desired .targets files are present, and if they're absent it
        installs the requested vsix extensions into the "source" VS install and then copies msbuild extensions from
        the source VS into the BuildTools install for the same major version.  If no VS version is available for
        temporary hosting of VS extensions, optionally installs a temporary version of Community Edition.

    .EXAMPLE
        # Installing SSIS and SSRS  into VS 2026 Community edition (temporary version).
        @(
            [PScustomObject]@{FullVsixName = 'ProBITools.MicrosoftAnalysisServicesModelingProjects2022'}
            [PScustomObject]@{FullVsixName = 'ProBITools.MicrosoftReportProjectsforVisualStudio2022'}
        ) |
        Install-BuildToolsMsBuildComponent `
            -ComponentTargetFileRelativePaths @(
                'Business Intelligence Semantic Model\1.0\Microsoft.AnalysisServices.VSHostBuilder.targets'
                'Reporting Services\Microsoft.ReportingServices.MSBuilder.targets'
            ) `
            -SourceSkuName Community `
            -SkuVersion (ConvertFrom-VSYear 2026) `
            -AllowVSCommunityEditionTempInstall `
            -Verbose
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param (
        # Extension name of the form "PublisherName.ExtensionName". eg
        # "ProBITools.MicrosoftAnalysisServicesModelingProjects2022"
        [Parameter (Position = 0, Mandatory, ValueFromPipelineByPropertyName)]
        [string[]] $FullVsixName,

        # Version of the Vsix extension to install.  If not provided, will install latest.
        [Parameter (Position = 1, ValueFromPipelineByPropertyName)]
        [string] $VsixVersion,

        # relative paths from $env:ProgramFiles\Microsoft Visual Studio\<versionyear>\<skuname>\MSBuild\
        [Parameter (Position = 2, Mandatory)]
        [string[]] $ComponentTargetFileRelativePaths,

        # the source SKU to copy from, should be "Community" or "Professional" or "Enterprise"
        [Parameter (Position = 3)]
        [string] $SourceSkuName,

        # if not provided, will just search all. vs2022 = '17'
        [Parameter (Position = 4)]
        [string] $SkuVersion,

        # Normally tests if the MS Build Components target files are already installed.  Note this is doing simple
        # file-presence checks, so it is not guaranteed they're fully-formed.  If skipped it will always attempt
        # download and install of the vsixes and then copying the msbuild components.
        [switch] $SkipTestMsBuildComponentsFirst,

        # If there is not a suitable version of VS to copy-from, and Community Edition is available, install a
        # temporary VS Community Edition to host the components.  This requires Chocolatey to be installed.  I
        # tried to do this with WinGet but our machine policy means WinGet isn't installed either and choco has
        # more Community versions.
        [switch] $AllowVSCommunityEditionTempInstall,

        # If a temporary Community Edition was installed, uninstall it.  Note that the code here uses
        # InstallCleanup.exe to purge the final bits of the install, which does not take a SkuName as a parameter,
        # so if you have two installs with the same SkuVersion it may not work.
        [switch] $SkipVSCommunityEditionUninstall
    )
    begin {
        $script:AbortFunction = $false
        $targetVs = Get-VisualStudio -SkuName BuildTools -SkuVersion $SkuVersion -OnlyLatest
        if (-not $targetVs) {
            throw "Requested buildtools install not found."
        }
        Write-Verbose "Found BuildTools $($targetVs.SkuVersion) at '$($targetVs.Installationpath)'"

        if (-not $SkipTestMsBuildComponentsFirst) {
            if (($ComponentTargetFileRelativePaths | Test-BuildToolsMsBuildComponent -SkuVersion $targetVs.SkuVersion) -contains $False) {
                "One or more required VS BuildTools $($targetVs.SkuVersion) msbuild components is missing, beginning '$( $MyInvocation.MyCommand )'..."
            } else {
                "All required VS BuildTools $($targetVs.SkuVersion) msbuild components are present, skipping '$( $MyInvocation.MyCommand )'..."
                $script:AbortFunction = $true
                return
            }
        }

        $sourceVs = Get-VisualStudio -SkuName $SourceSkuName -SkuVersion $targetVs.SkuVersion -OnlyLatest -IncludeIncomplete

        $vsCommunityEditionChocoName = $null
        if (-not $sourceVs) {
            if ($AllowVSCommunityEditionTempInstall -and (@($null, 'Community') -contains $SourceSkuName)) { #we don't want to do this if SourceSkuName isn't blank or Community
                $vsCommunityEditionChocoName = "visualstudio$(ConvertTo-VSYear $SkuVersion)community"
                $vsCommunityEditionChocoPackageParameters = '--quiet'
                "### Temporarily Installing $vsCommunityEditionChocoName... ###"
                if (-not (Get-Command choco -ErrorAction SilentlyContinue)) {
                    throw "Chocolatey command 'choco' not found. Chocolatey is required to run with '-AllowVSCommunityEditionTempInstall' mode."
                }
                (& choco install $vsCommunityEditionChocoName --package-parameters $vsCommunityEditionChocoPackageParameters -y) | Write-Verbose
                Import-Module "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1"; Update-SessionEnvironment

                $SourceSkuName = 'Community'
                $sourceVs = Get-VisualStudio -SkuName $SourceSkuName -SkuVersion $targetVs.SkuVersion -OnlyLatest -IncludeIncomplete
            } else {
                throw "Found no corresponding non-buildtools version of VS for BuildTools $($targetVs.SkuVersion)."
            }
        }
    }
    process {
        if ($script:AbortFunction) { return }
        if ($sourceVs) { #sourceVs is not set if we aborted because nothing needed doing.
            Install-Vsix $FullVsixName $VsixVersion $sourceVs.SkuName $sourceVs.SkuVersion $sourceVs.InstallationPath -AsAdmin -Force
        } else {
            throw "No matching source Visual Studio version was found, cannot continue."
        }
    }
    end {
        if ($script:AbortFunction) { return }
        if ($sourceVs) {
            "Copying components..."
            $ComponentTargetFileRelativePaths | ForEach-Object {
                $componentTargetFileRelativePath = $_
                Copy-BuildToolsMsBuildComponent $componentTargetFileRelativePath $sourceVs.SkuName -SkuVersion $targetVs.SkuVersion
            }
        } else {
            throw "No matching source Visual Studio version was found, cannot continue."
        }

        # uninstall Community if a temp Community was installed.
        if ($vsCommunityEditionChocoName -and (-not $SkipVSCommunityEditionUninstall)) {
            $similarVs = Get-VisualStudio -SkuVersion $sourceVs.SkuVersion -IncludeAllSkus -IncludeIncomplete | Where-Object {
                ($_.SkuVersion -eq $sourceVs.SkuVersion) -and ($_.SkuName -ne 'Community')
            }

            if ($similarVs) {
                Write-Warning "There exists an install of VS $($similarVs.SkuName) with the exact same full version as VS Community $($similarVs.SkuVersion)."
                Write-Warning "This means it is not safe to run InstallCleanup.exe, which is necessary for this process.  Skipping VS Community uninstall cleanup."
            }

            "Uninstalling $vsCommunityEditionChocoName..."
            (& choco uninstall $vsCommunityEditionChocoName -y ) | Write-Verbose

            if (-not $similarVs) {
                # since Get-VisualStudio returns incomplete uninstalls and installs, we must fully purge the removed VS Community install.
                "Cleaning up install of VS Community version $($sourceVs.SkuVersion)."
                & "$(Get-VSInstallerDirectory)\InstallCleanup.exe" -i $sourceVs.SkuVersion

                # force-remove the chocolatey entry for vs community, often left behind accidentally
                (& choco uninstall $vsCommunityEditionChocoName -y -n) | Write-Verbose
            }
            Import-Module "$env:ChocolateyInstall\helpers\chocolateyProfile.psm1"; Update-SessionEnvironment
        }
        Write-Verbose "Done '$( $MyInvocation.MyCommand )'."
    }
}


# expose above functions as module members
Export-ModuleMember -Function * -Alias *

#region Private Functions
# functions declared after Export-ModuleMember are not exported.


function Get-VSInstallerDirectory {
    <#
    .SYNOPSIS
        PRIVATE: Get the VS installer directory path.
    #>
    [OutputType([string])]
    [CmdletBinding()]
    param()
    $vsInstallerDirectory = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer"
    if (-not (Test-Path $vsInstallerDirectory)) {
        throw "VS installer directory not found at $vsInstallerDirectory"
    }
    # output
    $vsInstallerDirectory
}


function Initialize-VsixID {
    <#
    .SYNOPSIS
     PRIVATE: Initialize VsixID if FullVsixName is provided and VsixID is null.
    #>
    [CmdletBinding()]
    param (
        [string[]] $FullVsixName,
        [string] $SkuName,
        [ref] $VsixID
    )
    if (-not $VsixID.Value) {
        $VsixID.Value = $FullVsixName |
            Get-VsixMarketplaceInfo -SkuName $SkuName |
            Select-Object -ExpandProperty VsixID
    }
}


function Initialize-VisualStudioInfo {
    <#
    .SYNOPSIS
     PRIVATE: Initialize the SkuName, SkuVersion, VSInstalledLocation parameters if not done already.
    #>
    [CmdletBinding()]
    param (
        [ref] $SkuName,
        [ref] $SkuVersion,
        [ref] $VSInstallationPath
    )
    if ((-not $SkuName.Value) -or (-not $SkuVersion.Value) -or (-not $VSInstallationPath.Value)) {
        $vs = Get-VisualStudio -SkuName $SkuName.Value -SkuVersion $SkuVersion.Value -IncludeIncomplete -OnlyLatest
        if (-not $vs) {
            throw "No acceptable VS install is available."
        }
        $VSInstallationPath.Value = $vs.installationPath
        $SkuName.Value = $vs.skuName
        $SkuVersion.Value = $vs.skuVersion
        Write-Verbose "Initialized. SkuName: $($SkuName.Value); SkuVersion: $($SkuVersion.Value); VSInstallationPath: $($VSInstallationPath.Value)"
    }
}


function Initialize-VsixInstallerPath {
    <#
    .SYNOPSIS
     PRIVATE: Given several places to search for VSIXInstaller.exe (not to be confused with vs_installer.exe),
     which one should be used?  Initialize to the correct installer.
    #>
    [CmdletBinding()]
    param (
        [Parameter (Position = 0, Mandatory)]
        [IO.DirectoryInfo] $VSInstallationPath,

        [Parameter (Position = 1)]
        [ref] $VsixInstallerPath
    )
    process {
        $getCommandVsixInstallerPath = Get-Command VSIXInstaller.exe -ErrorAction SilentlyContinue
        $vsInstallationVsixInstallerPath = "$($VSInstallationPath)\Common7\IDE\VSIXInstaller.exe"

        if ($VsixInstallerPath.Value -and (Test-Path $VsixInstallerPath.Value)) {
            # do nothing, $VsixInstallerPath is already correct.
        } elseif ($VSInstallationPath -and (Test-Path $vsInstallationVsixInstallerPath)) {
            $VsixInstallerPath.Value = $vsInstallationVsixInstallerPath
        } elseif ($getCommandVsixInstallerPath) {
            $VsixInstallerPath.Value = $getCommandVsixInstallerPath.Name
        } else {
            Write-Error "Could not find VSIXInstaller.exe"
        }
    }
}


function Convert-FilesystemPathSeparatorChar {
    <#
    .SYNOPSIS
     PRIVATE: Converts the path separator chars in a filesystem path to OS standard.
    #>
    param (
        # a filesystem path
        [Parameter (Position = 0, Mandatory, ValueFromPipeline)][AllowEmptyString()]
        [string] $Path
    )
    process {
        $Path -replace '[\\/]', [IO.Path]::DirectorySeparatorChar
    }
}


function Split-FilesystemPathSeparator {
    <#
    .SYNOPSIS
     PRIVATE: Converts the path separator chars in a filesystem path to OS standard.
    #>
    [CmdletBinding()]
    param (
        # a filesystem path
        [Parameter (Position = 0, Mandatory, ValueFromPipeline)][AllowEmptyString()]
        [string] $Path,
        [switch] $RemoveCurrentDirDot
    )
    process {
        $PathParts = (Convert-FilesystemPathSeparatorChar $Path).Split([IO.Path]::DirectorySeparatorChar)
        if ($RemoveCurrentDirDot) {
            $PathParts = $PathParts | Where-Object {
                $_ -ne '.'
            }
        }
        $PathParts
    }
}


function Test-VsixInstalledByList {
    <#
    .SYNOPSIS
     PRIVATE: Test if the given extension is present in the given list.

    .OUTPUTS
     $true if *any* of the VsixID & VsixVersion are found in InstalledVsixList, $false otherwise.
    #>
    [OutputType([bool])]
    [CmdletBinding()]
    param (
        # ID of the vsix to test.
        [Parameter (Position = 0, Mandatory, ValueFromPipelineByPropertyName)]
        [string] $VsixID,

        # Version of the vsix to check.  Optional.
        [Parameter (Position = 1, ValueFromPipelineByPropertyName)]
        [string] $VsixVersion,

        # array of extensions of the form returned by Get-VsixInstalled
        [Parameter (Position = 2, Mandatory)]
        [object[]] $InstalledVsixList
    )
    process {
        [bool] (
            $InstalledVsixList | Where-Object {
                ($_.VsixID -eq $VsixID) -and ((-not $VsixVersion) -or ($_.VsixVersion -eq $VsixVersion))
            }
        )
    }
}
#endregion
