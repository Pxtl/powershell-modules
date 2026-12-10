# Custom types for VsixGet.
<#
.SYNOPSIS
 Exception class for VsixInstaller.exe - powershell does not allow accessing members in a Catch unless you use a
 custom exception.
#>
class VsixCommandLineException : System.Exception {
	[uint32] $ErrorCode
	[string[]] $LogContent
	VsixCommandLineException([uint32] $ErrorCode, [string] $Message, [string[]] $LogContent) : base("Program terminated with exit code '$ErrorCode'. Message: $Message") {
		$this.LogContent = $LogContent
		$this.ErrorCode = $ErrorCode
	}
}
