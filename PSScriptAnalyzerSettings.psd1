@{
    IncludeDefaultRules = $true
    Severity            = @('Error', 'Warning')

    ExcludeRules        = @(
        # The box's password is Vagrant's well-known one, so it is no secret to protect.
        'PSAvoidUsingConvertToSecureStringWithPlainText'
    )

    Rules               = @{
        PSUseConsistentIndentation = @{ Enable = $true; IndentationSize = 4; Kind = 'space' }
        # Assignments in a hashtable are aligned.
        PSUseConsistentWhitespace  = @{ Enable = $true; IgnoreAssignmentOperatorInsideHashTable = $true }
        PSPlaceOpenBrace           = @{ Enable = $true; OnSameLine = $true }
        PSAvoidUsingCmdletAliases  = @{ Enable = $true }
        PSUseApprovedVerbs         = @{ Enable = $true }
    }
}
