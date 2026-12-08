@{
	RootModule = 'PSVsixGet.psm1'
	ModuleVersion = '0.1.0'
	# CompatiblePSEditions = @()
	GUID = '6006a9d9-55db-4ff5-a96a-f614b9722506'
    Author = 'Martin C Zarate (AKA Pxtl)'
	Copyright = '(c) 2024 Martin C Zarate.'
	Description = @'
		Tool for installing Visual Studio extensions into Visual Studio Professional, Community and Enterprise (not Code).
		Also includes workaround functions for installing vsix-deployed msbuild components into Visual Studio BuildTools,
		which normally does not support vsix files.
'@

	PowerShellVersion = '5.0'

	# DO NOT ADD DEPENDENCIES TO THIS.
	RequiredModules = @()

	ScriptsToProcess = @('CustomTypes.ps1')
    CompatiblePSEditions = @('Desktop', 'Core')
	PrivateData = @{ PSData = @{
		LicenseUri = 'https://github.com/Pxtl/powershell-modules?tab=MIT-1-ov-file'
        ProjectUri = 'https://github.com/Pxtl/powershell-modules'
		# IconUri = ''
		ReleaseNotes = @'
			v0.1.0
			Initial version
			- commands to test the presence of Vsix extensions in a VS installation
			- commands for installing Vsix files into any VS installation
			- workaround commands tools to copy Vsix msbuild modules into VS BuildTools
'@
	} } # End of PrivateData hashtable

	# HelpInfoURI = ''
	# DefaultCommandPrefix = ''
}
