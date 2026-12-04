#################################################
# HelloID-Conn-Prov-Target-AFAS-Profit-Users-Disable
# PowerShell V2
#################################################

# Enable TLS1.2
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

#region functions
function Resolve-AFASProfitError {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [object]
        $ErrorObject
    )
    process {
        $httpErrorObj = [PSCustomObject]@{
            ScriptLineNumber = $ErrorObject.InvocationInfo.ScriptLineNumber
            Line             = $ErrorObject.InvocationInfo.Line
            ErrorDetails     = $ErrorObject.Exception.Message
            FriendlyMessage  = $ErrorObject.Exception.Message
        }
        if (-not [string]::IsNullOrEmpty($ErrorObject.ErrorDetails.Message)) {
            $httpErrorObj.ErrorDetails = $ErrorObject.ErrorDetails.Message
        }
        elseif ($ErrorObject.Exception.GetType().FullName -eq 'System.Net.WebException') {
            if ($null -ne $ErrorObject.Exception.Response) {
                $streamReaderResponse = [System.IO.StreamReader]::new($ErrorObject.Exception.Response.GetResponseStream()).ReadToEnd()
                if (-not [string]::IsNullOrEmpty($streamReaderResponse)) {
                    $httpErrorObj.ErrorDetails = $streamReaderResponse
                }
            }
        }
        try {
            $errorDetailsObject = ($httpErrorObj.ErrorDetails | ConvertFrom-Json)
            if ($null -ne $errorDetailsObject.externalMessage) {
                $httpErrorObj.FriendlyMessage = $errorDetailsObject.externalMessage
            }
            else {
                $httpErrorObj.FriendlyMessage = $errorDetailsObject
            }
        }
        catch {
            $httpErrorObj.FriendlyMessage = "[$($httpErrorObj.ErrorDetails)]"
        }
        Write-Output $httpErrorObj
    }
}
#endregion

try {
    # Verify if [accountReference] has a value
    if ([string]::IsNullOrEmpty($($actionContext.References.Account))) {
        throw 'The account reference could not be found'
    }
    if ($actionContext.References.Account -match '[,;]') {
        throw 'Account reference contains a comma or semicolon, which cannot be used in AFAS filter values'
    }

    Write-Information 'Verifying if an AFAS Profit account exists'

    # Create authorization headers using OAuth client credentials
    $tokenUri = "$($actionContext.Configuration.BaseUri)/oauth/token"
    Write-Verbose "Requesting OAuth access token from [$tokenUri]"

    $tokenRequestBody = @{
        grant_type    = 'client_credentials'
        client_id     = $actionContext.Configuration.ClientId
        client_secret = $actionContext.Configuration.ClientSecret
    }

    $splatTokenParams = @{
        Uri             = $tokenUri
        Method          = 'POST'
        Body            = $tokenRequestBody
        ContentType     = 'application/x-www-form-urlencoded'
        UseBasicParsing = $true
        ErrorAction     = 'Stop'
        Verbose         = $false
    }

    $tokenResponse = Invoke-RestMethod @splatTokenParams

    if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.access_token)) {
        throw 'OAuth token endpoint did not return an access_token.'
    }

    if ([String]::IsNullOrWhiteSpace([String]$tokenResponse.token_type) -or ([String]$tokenResponse.token_type).ToLowerInvariant() -ne 'bearer') {
        throw "OAuth token endpoint returned an unexpected token_type [$($tokenResponse.token_type)]. Expected [Bearer]."
    }

    $headers = @{
        Authorization = "$($tokenResponse.token_type) $($tokenResponse.access_token)"
        IntegrationId = '45963_140664' # Fixed value - Tools4ever Partner Integration ID
    }

    $splatQueryParams = @{
        Uri             = "$($actionContext.Configuration.BaseUri)/connectors/$($actionContext.Configuration.GetConnector)?filterfieldids=BcCo&filtervalues=$([uri]::EscapeDataString($actionContext.References.Account))&operatortypes=1"
        Headers         = $headers
        Method          = 'GET'
        ContentType     = 'application/json;charset=utf-8'
        UseBasicParsing = $true
        ErrorAction     = 'Stop'
        Verbose         = $false
    }

    $correlatedAccount = @((Invoke-RestMethod @splatQueryParams).rows)

    if ($correlatedAccount.Count -eq 1) {
        $correlatedAccount = $correlatedAccount[0]
        $lifecycleProcess = 'DisableAccount'

        if ([string]::IsNullOrWhiteSpace([string]$correlatedAccount.UsId)) {
            throw 'Correlated AFAS user is missing required identifier [Gebruiker/UsId]. Verify the AFAS GetConnector output.'
        }
    }
    elseif ($correlatedAccount.Count -gt 1) {
        throw "Multiple AFAS Profit users found for person number [$($actionContext.References.Account)]: [$(@($correlatedAccount.UsId) -join ', ')]"
    }
    else {
        $lifecycleProcess = 'NotFound'
    }

    # Process
    switch ($lifecycleProcess) {
        'DisableAccount' {
            # Nm is mandatory; fall back to UsId when AFAS has no name on file.
            $userDescription = [string]$correlatedAccount.Nm
            if ([string]::IsNullOrWhiteSpace($userDescription)) {
                $userDescription = [string]$correlatedAccount.UsId
            }

            # Mandatory fields
            $fieldsToUpdate = [ordered]@{
                Nm   = $userDescription
                MtCd = 1 # Import without changing the block status
            }

            if ($actionContext.Origin -ne 'reconciliation') {
                # A collaboration user (meewerkgebruiker) has a UsId with the participant number of another AFAS environment. Its e-mail, UPN and UsId are managed there.
                $protectedFields = @()
                $memberId = ([string]$actionContext.Configuration.MemberId).Trim()
                if (-not [string]::IsNullOrEmpty($memberId) -and ([string]$correlatedAccount.UsId).Split('.')[0] -ne $memberId) {
                    $protectedFields = @('EmAd', 'Upn', 'UsId', 'XOEA')
                    Write-Information "AFAS user [$($correlatedAccount.UsId)] does not start with participant number [$memberId] and is treated as a collaboration user. Fields [$($protectedFields -join ', ')] are not updated."
                }

                foreach ($property in $actionContext.Data.PSObject.Properties) {
                    if ($property.Name -notin $protectedFields) {
                        $fieldsToUpdate[$property.Name] = $property.Value
                    }
                }
            }
            else {
                # Reconciliation fallback for disable behavior when no mapping data is available. Disable always blocks the user, so the next account import returns the user as disabled.
                $disableMode = [string]$actionContext.Configuration.DisableMode
                switch ($disableMode) {
                    'blockKeepGroupsDisableOutSite' {
                        $fieldsToUpdate['Site'] = 'false'
                        $fieldsToUpdate['MtCd'] = 2
                        break
                    }
                    'blockRemoveGroupsDisableOutSite' {
                        $fieldsToUpdate['Site'] = 'false'
                        $fieldsToUpdate['MtCd'] = 0
                        break
                    }
                    default {
                        throw "Unsupported DisableMode value [$disableMode]"
                    }
                }
            }


            $updateAccount = [PSCustomObject]@{
                KnUser = @{
                    Element = @{
                        '@UsId' = $correlatedAccount.UsId
                        Fields  = $fieldsToUpdate
                    }
                }
            }

            $body = ($updateAccount | ConvertTo-Json -Depth 10)
            $fieldsInPayload = ($fieldsToUpdate.Keys | ForEach-Object { [string]$_ }) -join ', '
            $splatUpdateParams = @{
                Uri             = "$($actionContext.Configuration.BaseUri)/connectors/$($actionContext.Configuration.UpdateConnector)"
                Headers         = $headers
                Method          = 'PUT'
                Body            = ([System.Text.Encoding]::UTF8.GetBytes($body))
                ContentType     = 'application/json;charset=utf-8'
                UseBasicParsing = $true
                ErrorAction     = 'Stop'
                Verbose         = $false
            }

            if (-not($actionContext.DryRun -eq $true)) {
                Write-Information "Disabling AFAS Profit account with accountReference: [$($actionContext.References.Account)]. Disable payload fields: [$fieldsInPayload]"
                $null = Invoke-RestMethod @splatUpdateParams
                $auditLogMessage = "Disabled AFAS Profit account with accountReference: [$($actionContext.References.Account)]. Disable payload fields: [$fieldsInPayload]"
            }
            else {
                Write-Information "[DryRun] Disable AFAS Profit account with accountReference: [$($actionContext.References.Account)], will be executed during enforcement. Disable payload fields: [$fieldsInPayload]"
                $auditLogMessage = "[DryRun] Would disable AFAS Profit account with accountReference: [$($actionContext.References.Account)]. Disable payload fields: [$fieldsInPayload]"
            }

            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = $auditLogMessage
                    IsError = $false
                })
            break
        }

        'NotFound' {
            Write-Information "AFAS Profit account: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"
            $outputContext.Success = $true
            $outputContext.AuditLogs.Add([PSCustomObject]@{
                    Message = "AFAS Profit account: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"
                    IsError = $false
                })
            break
        }
    }
    
}
catch {
    $outputContext.Success = $false
    $ex = $PSItem

    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-AFASProfitError -ErrorObject $ex
        $auditLogMessage = "Could not disable AFAS-Profit account: [$($actionContext.References.Account)]. Error: $($errorObj.FriendlyMessage)"
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
    }
    else {
        $auditLogMessage = "Could not disable AFAS-Profit account: [$($actionContext.References.Account)]. Error: $($ex.Exception.Message)"
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    }

    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Message = $auditLogMessage
            IsError = $true
        })
}
