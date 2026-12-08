#script to test all of VsixGet as is practical
#TODO: proper test framework
[cmdletbinding()]
param()

Import-Module "$PSScriptRoot\..\..\src\VsixGet\VsixGet.psd1" -Force -Verbose:$false

"TESTING $(Get-Date): Uninstall SSAS and SSRS from VSCommunity if VSCommunity is installed..."
$vs = Get-VisualStudioInfo -SkuName Community -SkuVersion (ConvertFrom-VsYear 2022) -OnlyLatest -IncludeIncomplete -Verbose:$VerbosePreference
if ($vs) {
	@('ProBITools.MicrosoftAnalysisServicesModelingProjects2022', 'ProBITools.MicrosoftReportProjectsforVisualStudio2022') |
		Uninstall-Vsix -SkuName Community -SkuVersion $vs.SkuVersion -Verbose:$VerbosePreference

	"TESTING $(Get-Date): Checking if SSAS was uninstalled properly..."
	$ssasInfo = Get-VsixMarketplaceInfo 'ProBITools.MicrosoftAnalysisServicesModelingProjects2022' Community -Verbose:$VerbosePreference
	$isSSASInstalled = Test-VsixInstalled -VsixID $ssasInfo.VsixID -VsixVersion $ssasInfo.LatestVsixVersion -SkuName Community -SkuVersion (ConvertFrom-VsYear 2022) -Verbose:$VerbosePreference
	if ($isSSASInstalled) {
		throw "Test-VsixInstalled returned true for SSAS after uninstall."
	}
} else {
	"... it isn't."
}

$vs = Get-VisualStudioInfo -SkuName BuildTools -SkuVersion (ConvertFrom-VsYear 2022) -OnlyLatest -Verbose:$VerbosePreference
if (-not $vs) {
	throw "Get-VisualStudioInfo says BuildTools is not installed.  Either Get-VisualStudioInfo failing or it's not installed. It is needed for this test."
}

"TESTING $(Get-Date): Removing modules (if any) from buildtools to test their installation..."
if (Test-Path "$($vs.InstallationPath)\MSBuild\Business Intelligence Semantic Model") {
	Remove-Item "$($vs.InstallationPath)\MSBuild\Business Intelligence Semantic Model" -Recurse
}
if (Test-Path "$($vs.InstallationPath)\MSBuild\Reporting Services") {
	Remove-Item "$($vs.InstallationPath)\MSBuild\Reporting Services" -Recurse
}

"TESTING $(Get-Date): Installing SSIS and SSRS into VS 2022 Community edition (temporary version, if needed) and then copying modules into BuildTools..."
@(
	[PScustomObject]@{FullVsixName = 'ProBITools.MicrosoftAnalysisServicesModelingProjects2022' }
	[PScustomObject]@{FullVsixName = 'ProBITools.MicrosoftReportProjectsforVisualStudio2022' }
) |
Install-BuildToolsMsBuildComponent `
	-ComponentTargetFileRelativePaths @(
		'Business Intelligence Semantic Model\1.0\Microsoft.AnalysisServices.VSHostBuilder.targets'
		'Reporting Services\Microsoft.ReportingServices.MSBuilder.targets'
	) `
	-SourceSkuName Community `
	-SkuVersion (ConvertFrom-VSYear 2022) `
	-AllowVSCommunityEditionTempInstall `
	-Verbose:$VerbosePreference

"TESTING $(Get-Date): Confirming .targets files for SSRS and SSAS module installation..."
if (-not (Test-Path "$($vs.InstallationPath)\MSBuild\Business Intelligence Semantic Model\1.0\Microsoft.AnalysisServices.VSHostBuilder.targets")) {
	throw "SSAS module was not installed correctly."
}
if (-not (Test-Path "$($vs.InstallationPath)\MSBuild\Reporting Services\Microsoft.ReportingServices.MSBuilder.targets")) {
	throw "SSRS module was not installed correctly."
}

"TESTING $(Get-Date): done."