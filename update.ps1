#################################################
# HelloID-Conn-Prov-Target-AFAS-Profit-Users-Update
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

function Invoke-AFASUserUpdate {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]
        $CurrentUsId,

        [Parameter(Mandatory)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]
        $Name,

        [Parameter(Mandatory)]
        [object]
        $FieldsToUpdate,

        [Parameter(Mandatory)]
        [hashtable]
        $Headers,

        [Parameter(Mandatory)]
        [string]
        $AccountReference
    )

    if (-not $FieldsToUpdate.Contains('Nm')) {
        # Nm is mandatory; fall back to UsId when AFAS has no name on file.
        $FieldsToUpdate['Nm'] = if ([string]::IsNullOrWhiteSpace($Name)) { $CurrentUsId } else { $Name }
    }

    $updateAccount = [PSCustomObject]@{
        KnUser = @{
            Element = @{
                '@UsId' = $CurrentUsId
                Fields  = $FieldsToUpdate
            }
        }
    }

    $body = ($updateAccount | ConvertTo-Json -Depth 10)
    $splatUpdateParams = @{
        Uri             = "$($actionContext.Configuration.BaseUri)/connectors/$($actionContext.Configuration.UpdateConnector)"
        Headers         = $Headers
        Method          = 'PUT'
        Body            = ([System.Text.Encoding]::UTF8.GetBytes($body))
        ContentType     = 'application/json;charset=utf-8'
        UseBasicParsing = $true
        ErrorAction     = 'Stop'
        Verbose         = $false
    }

    Write-Information "Updating AFAS Profit account with accountReference: [$AccountReference]"
    $null = Invoke-RestMethod @splatUpdateParams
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

    $lifecycleActionList = @()
    $updateUserIdEnabled = [bool]$actionContext.Configuration.UpdateUserId
    $newUsId = $null
    $currentUsId = $null
    $accountPropertiesChanged = @()
    if ($correlatedAccount.Count -eq 1) {
        $correlatedAccount = $correlatedAccount[0]
        $outputContext.AccountReference = [string]$correlatedAccount.BcCo
        $currentUsId = [string]$correlatedAccount.UsId

        $outputContext.PreviousData = $correlatedAccount | Select-Object -Property $outputContext.Data.PSObject.Properties.Name

        # A collaboration user (meewerkgebruiker) has a UsId with the participant number of another AFAS environment. Its e-mail, UPN and UsId are managed there.
        $protectedFields = @()
        $memberId = ([string]$actionContext.Configuration.MemberId).Trim()
        if (-not [string]::IsNullOrEmpty($memberId) -and $currentUsId.Split('.')[0] -ne $memberId) {
            $protectedFields = @('EmAd', 'Upn', 'UsId', 'XOEA')
            Write-Information "AFAS user [$currentUsId] does not start with participant number [$memberId] and is treated as a collaboration user. Fields [$($protectedFields -join ', ')] are not updated."
            foreach ($field in $protectedFields) {
                if ($outputContext.Data.PSObject.Properties.Name -contains $field -and $null -ne $correlatedAccount.PSObject.Properties[$field]) {
                    $outputContext.Data.$field = $correlatedAccount.$field
                }
            }
        }

        # Compare only mapped values, normalized to avoid type-based changes and mutation of input data.
        # An empty or null mapped value clears the field in AFAS. UsId cannot be cleared.
        $mappedProperties = @($actionContext.Data.PSObject.Properties | Where-Object {
                $_.Name -ne 'BcCo' -and $_.Name -notin $protectedFields -and ($updateUserIdEnabled -or $_.Name -ne 'UsId') -and
                $null -ne $correlatedAccount.PSObject.Properties[$_.Name] -and
                -not ($_.Name -eq 'UsId' -and [string]::IsNullOrEmpty([string]$_.Value))
            } | ForEach-Object {
                # AFAS clears text fields with an empty string, not with JSON null. AFAS returns empty fields as null, which compares as an empty string.
                $value = if ($null -eq $_.Value) { '' } else { $_.Value }
                if ($value -is [string] -and $value -match '^(true|false)$') {
                    $value = [bool]::Parse($value)
                }
                $comparisonValue = if ($value -is [bool]) { $value.ToString().ToLowerInvariant() } else { [string]$value }
                [PSCustomObject]@{ Name = $_.Name; Value = $comparisonValue; MappedValue = $value }
            })

        $currentProperties = @($mappedProperties | ForEach-Object {
                $currentProperty = $correlatedAccount.PSObject.Properties[$_.Name]
                $currentValue = if ($null -eq $currentProperty) { $null } else { $currentProperty.Value }
                $comparisonValue = if ($currentValue -is [bool]) { $currentValue.ToString().ToLowerInvariant() } else { [string]$currentValue }
                [PSCustomObject]@{ Name = $_.Name; Value = $comparisonValue }
            })

        $splatCompareProperties = @{
            ReferenceObject  = $currentProperties
            DifferenceObject = $mappedProperties
            Property         = @('Name', 'Value')
        }
        $propertiesChanged = @(Compare-Object @splatCompareProperties -PassThru | Where-Object { $_.SideIndicator -eq '=>' })
        $usIdChange = @($propertiesChanged | Where-Object { $_.Name -eq 'UsId' })
        $accountPropertiesChanged = @($propertiesChanged | Where-Object { $_.Name -ne 'UsId' })

        # Depending on connector configuration, allow changes of the User ID (UsId).
        if ($updateUserIdEnabled -and $usIdChange.Count -gt 0 -and $actionContext.AccountCorrelated) {
            $newUsId = [string]($usIdChange | Select-Object -First 1 -ExpandProperty MappedValue)
            $lifecycleActionList += @('UpdateUserId')
        }
        # Keep UsId in output data aligned with the current AFAS value when it exists in mapping.
        elseif ($outputContext.Data.PSObject.Properties.Name -contains 'UsId') {
            $outputContext.Data.UsId = $correlatedAccount.UsId
        }

        if ($accountPropertiesChanged.Count -gt 0) {
            $lifecycleActionList += @('UpdateAccount')
        }

        if ($lifecycleActionList.Count -eq 0) {
            $lifecycleActionList += @('NoChanges')
        }
    }
    elseif ($correlatedAccount.Count -gt 1) {
        throw "Multiple AFAS Profit users found for person number [$($actionContext.References.Account)]: [$(@($correlatedAccount.UsId) -join ', ')]"
    }
    else {
        $lifecycleActionList += @('NotFound')
    }

    # Process
    foreach ($action in $lifecycleActionList) {
        switch ($action) {
            'UpdateUserId' {
                Write-Information "Account property(s) required to update: UsId"
                $previousUsId = $currentUsId

                # Default body for update.
                $fieldsToUpdate = [ordered]@{
                    MtCd    = 4
                    UsIdNew = $newUsId
                }

                if (-not($actionContext.DryRun -eq $true)) {
                    $splatUserUpdateParams = @{
                        CurrentUsId      = $currentUsId
                        Name             = $correlatedAccount.Nm
                        FieldsToUpdate   = $fieldsToUpdate
                        Headers          = $headers
                        AccountReference = $actionContext.References.Account
                    }

                    Invoke-AFASUserUpdate @splatUserUpdateParams
                }
                else {
                    Write-Information "[DryRun] Update AFAS Profit account UsId with accountReference: [$($actionContext.References.Account)], will be executed during enforcement"
                }

                # If UsId was changed, next actions in this run must target the new UsId.
                $currentUsId = $newUsId
                $outputContext.Data | Add-Member -MemberType NoteProperty -Name 'UsId' -Value $newUsId -Force
                
                $outputContext.Data | Add-Member -MemberType NoteProperty -Name 'BcCo' -Value $correlatedAccount.BcCo -Force
                $outputContext.Success = $true
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'UpdateAccount'
                        Message = "Update account was successful, Account [UsId: $($previousUsId)] updated to [UsId: $($newUsId)]"
                        IsError = $false
                    })
                break
            }

            'UpdateAccount' {
                Write-Information "Account property(s) required to update: $($accountPropertiesChanged.Name -join ', ')"

                # Default body for update.
                $fieldsToUpdate = [ordered]@{
                    MtCd = 1
                }

                # Add changed properties to Fields payload.
                foreach ($property in $accountPropertiesChanged) {
                    $fieldsToUpdate[$property.Name] = $property.MappedValue
                }

                if (-not($actionContext.DryRun -eq $true)) {
                    $splatUserUpdateParams = @{
                        CurrentUsId      = $currentUsId
                        Name             = $correlatedAccount.Nm
                        FieldsToUpdate   = $fieldsToUpdate
                        Headers          = $headers
                        AccountReference = $actionContext.References.Account
                    }

                    Invoke-AFASUserUpdate @splatUserUpdateParams
                }
                else {
                    Write-Information "[DryRun] Update AFAS Profit account with accountReference: [$($actionContext.References.Account)], will be executed during enforcement"
                }

                # 1 - Update outputContext.Data with changed values only, leaving unchanged values as-is.
                foreach ($property in $accountPropertiesChanged) {
                    $outputContext.Data | Add-Member -MemberType NoteProperty -Name $property.Name -Value $property.MappedValue -Force
                }
                $outputContext.Data | Add-Member -MemberType NoteProperty -Name 'BcCo' -Value $correlatedAccount.BcCo -Force
                $outputContext.Success = $true
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'UpdateAccount'
                        Message = "Update account was successful, Account property(s) updated: [$($accountPropertiesChanged.Name -join ',')]"
                        IsError = $false
                    })
                break
            }

            'NoChanges' {
                Write-Information "No changes to AFAS Profit account with accountReference: [$($actionContext.References.Account)]"

                $outputContext.Data | Add-Member -MemberType NoteProperty -Name 'BcCo' -Value $correlatedAccount.BcCo -Force
                $outputContext.Success = $true
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'UpdateAccount'
                        Message = "Skipped updating AFAS Profit account with accountReference: [$($actionContext.References.Account)]. Reason: No changes."
                        IsError = $false
                    })
                break
            }

            'NotFound' {
                Write-Information "AFAS Profit account with accountReference: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"

                $outputContext.Success = $false
                $outputContext.AuditLogs.Add([PSCustomObject]@{
                        Action  = 'UpdateAccount'
                        Message = "AFAS Profit account with accountReference: [$($actionContext.References.Account)] could not be found, indicating that it may have been deleted"
                        IsError = $true
                    })
                break
            }
        }
    }
}
catch {
    $outputContext.Success = $false
    $ex = $PSItem

    if ($($ex.Exception.GetType().FullName -eq 'Microsoft.PowerShell.Commands.HttpResponseException') -or
        $($ex.Exception.GetType().FullName -eq 'System.Net.WebException')) {
        $errorObj = Resolve-AFASProfitError -ErrorObject $ex
        $auditLogMessage = "Could not update AFAS-Profit account: [$($actionContext.References.Account)]. Error: $($errorObj.FriendlyMessage)"
        Write-Warning "Error at Line '$($errorObj.ScriptLineNumber)': $($errorObj.Line). Error: $($errorObj.ErrorDetails)"
    }
    else {
        $auditLogMessage = "Could not update AFAS-Profit account: [$($actionContext.References.Account)]. Error: $($ex.Exception.Message)"
        Write-Warning "Error at Line '$($ex.InvocationInfo.ScriptLineNumber)': $($ex.InvocationInfo.Line). Error: $($ex.Exception.Message)"
    }

    $outputContext.AuditLogs.Add([PSCustomObject]@{
            Action  = 'UpdateAccount'
            Message = $auditLogMessage
            IsError = $true
        })
}
