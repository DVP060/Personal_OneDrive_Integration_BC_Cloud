codeunit 50300 "OneDrive Personal Integration"
{
    Access = Public;

    var
        OAuthAuthorityUrlTxt: Label 'https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize', Locked = true;
        TokenEndpointUrlTxt: Label 'https://login.microsoftonline.com/consumers/oauth2/v2.0/token', Locked = true;
        GraphUploadUrlTxt: Label 'https://graph.microsoft.com/v1.0/me/drive/root:/%1/%2:/content', Locked = true;
        GraphDownloadByIdUrlTxt: Label 'https://graph.microsoft.com/v1.0/me/drive/items/%1/content', Locked = true;
        GraphListChildrenUrlTxt: Label 'https://graph.microsoft.com/v1.0/me/drive/root:/%1:/children', Locked = true;
        ClientSecretKeyTxt: Label 'OneDrivePersonal_ClientSecretRaw', Locked = true;
        ClientSecretUrlEncodedKeyTxt: Label 'OneDrivePersonal_ClientSecretEncoded', Locked = true;
        RefreshTokenKeyTxt: Label 'OneDrivePersonal_RefreshToken', Locked = true;
        AccessTokenKeyTxt: Label 'OneDrivePersonal_AccessToken', Locked = true;

    [NonDebuggable]
    procedure SaveClientSecret(PlainClientSecret: Text)
    var
        TypeHelper: Codeunit "Type Helper";
        RawSecret: SecretText;
        EncodedSecret: SecretText;
        EncodedText: Text;
    begin
        if PlainClientSecret = '' then begin
            if IsolatedStorage.Contains(ClientSecretKeyTxt, DataScope::Module) then
                IsolatedStorage.Delete(ClientSecretKeyTxt, DataScope::Module);
            if IsolatedStorage.Contains(ClientSecretUrlEncodedKeyTxt, DataScope::Module) then
                IsolatedStorage.Delete(ClientSecretUrlEncodedKeyTxt, DataScope::Module);
            exit;
        end;

        RawSecret := PlainClientSecret;
        EncodedText := TypeHelper.UriEscapeDataString(PlainClientSecret);
        EncodedSecret := EncodedText;

        IsolatedStorage.Set(ClientSecretKeyTxt, RawSecret, DataScope::Module);
        IsolatedStorage.Set(ClientSecretUrlEncodedKeyTxt, EncodedSecret, DataScope::Module);
    end;

    procedure HasClientSecret(): Boolean
    begin
        exit(IsolatedStorage.Contains(ClientSecretKeyTxt, DataScope::Module));
    end;

    procedure IsConnected(): Boolean
    begin
        exit(IsolatedStorage.Contains(RefreshTokenKeyTxt, DataScope::Module));
    end;

    procedure AuthorizeHotmailAccount()
    var
        OneDriveSetup: Record "OneDrive Personal Setup";
        TypeHelper: Codeunit "Type Helper";
        OAuthDialog: Page "OneDrive OAuth2 Dialog";
        AuthRequestUrl: Text;
        AuthCode: Text;
        AuthError: Text;
        StateGuid: Text;
        CleanClientId: Text;
        CleanRedirectUrl: Text;
    begin
        OneDriveSetup.GetRecordOnce();
        OneDriveSetup.TestField("Client ID");
        OneDriveSetup.TestField("Redirect URL");

        //Checking Client Secret exists in IsolatedStorage
        if not HasClientSecret() then
            Error('Please enter the Client Secret before authorizing.');

        //Initilize ClientId, RedirectUrl without spaces and StateGuid
        CleanClientId := DelChr(OneDriveSetup."Client ID", '<>', ' ');
        CleanRedirectUrl := DelChr(OneDriveSetup."Redirect URL", '<>', ' ');
        StateGuid := Format(CreateGuid(), 0, 4);

        //Prepare the Authentication Request URL
        AuthRequestUrl :=
            OAuthAuthorityUrlTxt +
            '?client_id=' + TypeHelper.UriEscapeDataString(CleanClientId) +
            '&response_type=code' +
            '&redirect_uri=' + TypeHelper.UriEscapeDataString(CleanRedirectUrl) +
            '&response_mode=query' +
            '&scope=Files.ReadWrite%20offline_access' +
            '&state=' + TypeHelper.UriEscapeDataString(StateGuid) +
            '&prompt=select_account';

        OAuthDialog.SetAuthUrl(AuthRequestUrl);
        OAuthDialog.RunModal();
        OAuthDialog.GetAuthResult(AuthCode, AuthError);

        if AuthError <> '' then
            Error('Microsoft Sign-In Error: %1', AuthError);

        if AuthCode = '' then
            Error('Sign-in popup was closed or blocked. Ensure browser popups are allowed and Redirect URL (%1) matches your BC environment.', CleanRedirectUrl);

        ExchangeCodeForTokens(AuthCode, CleanClientId, CleanRedirectUrl);

        Message('Successfully connected to your Hotmail OneDrive account.');
    end;

    [NonDebuggable]
    local procedure ExchangeCodeForTokens(AuthCode: Text; ClientId: Text; RedirectUrl: Text)
    var
        TypeHelper: Codeunit "Type Helper";
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Content: HttpContent;
        ContentHeaders: HttpHeaders;
        EncodedClientSecret: SecretText;
        DecodedAuthCode: Text;
        PrefixBody: Text;
        RequestBody: SecretText;
        NewAccessToken: SecretText;
        NewRefreshToken: SecretText;
        ResponseText: Text;
        JsonObj: JsonObject;
        JsonTok: JsonToken;
    begin
        EncodedClientSecret := GetEncodedClientSecret();

        // Decode first in case OAuth2ControlAddIn returned URL-encoded characters (%2F, %2B, etc.), then encode once cleanly
        DecodedAuthCode := TypeHelper.UrlDecode(AuthCode);

        PrefixBody :=
            'client_id=' + TypeHelper.UriEscapeDataString(ClientId) +
            '&grant_type=authorization_code' +
            '&code=' + TypeHelper.UriEscapeDataString(DecodedAuthCode) +
            '&redirect_uri=' + TypeHelper.UriEscapeDataString(RedirectUrl) +
            '&scope=Files.ReadWrite%20offline_access' +
            '&client_secret=';

        RequestBody := SecretStrSubstNo('%1%2', PrefixBody, EncodedClientSecret);

        Content.WriteFrom(RequestBody);
        Content.GetHeaders(ContentHeaders);
        ContentHeaders.Clear();
        ContentHeaders.Add('Content-Type', 'application/x-www-form-urlencoded');

        Request.Method('POST');
        Request.SetRequestUri(TokenEndpointUrlTxt);
        Request.Content(Content);

        if not Client.Send(Request, Response) then
            Error('Failed to connect to Microsoft token endpoint.');

        Response.Content().ReadAs(ResponseText);
        if not Response.IsSuccessStatusCode() then
            Error('Token Exchange Failed (HTTP %1): %2', Response.HttpStatusCode(), ResponseText);

        JsonObj.ReadFrom(ResponseText);

        if JsonObj.Get('access_token', JsonTok) then begin
            NewAccessToken := JsonTok.AsValue().AsText();
            IsolatedStorage.Set(AccessTokenKeyTxt, NewAccessToken, DataScope::Module);
        end else
            Error('No access_token returned: %1', ResponseText);

        if JsonObj.Get('refresh_token', JsonTok) then begin
            NewRefreshToken := JsonTok.AsValue().AsText();
            IsolatedStorage.Set(RefreshTokenKeyTxt, NewRefreshToken, DataScope::Module);
        end else
            Error('No refresh_token returned. Ensure "offline_access" permission is configured in Entra ID.');
    end;

    procedure UploadStreamToOneDrive(FolderName: Text; FileName: Text; FileInStream: InStream): Boolean
    var
        TypeHelper: Codeunit "Type Helper";
        AccessToken: SecretText;
        UploadUrl: Text;
        HttpStatusCode: Integer;
        ResponseText: Text;
        CleanFolderName: Text;
        CleanFileName: Text;
    begin
        CleanFolderName := DelChr(FolderName, '<>', '/\ ');
        CleanFileName := DelChr(FileName, '<>', '/\ ');
        if (CleanFolderName = '') or (CleanFileName = '') then
            Error('Both Folder Name and File Name must be specified.');

        UploadUrl := StrSubstNo(
            GraphUploadUrlTxt,
            TypeHelper.UriEscapeDataString(CleanFolderName),
            TypeHelper.UriEscapeDataString(CleanFileName));

        if not IsolatedStorage.Get(AccessTokenKeyTxt, DataScope::Module, AccessToken) then
            AccessToken := RefreshAccessToken()
        else
            if AccessToken.IsEmpty() then
                AccessToken := RefreshAccessToken();

        if not SendPutRequest(UploadUrl, FileInStream, AccessToken, HttpStatusCode, ResponseText) then begin
            if HttpStatusCode = 401 then begin
                AccessToken := RefreshAccessToken();
                FileInStream.ResetPosition();
                if SendPutRequest(UploadUrl, FileInStream, AccessToken, HttpStatusCode, ResponseText) then
                    exit(true);
            end;
            Error('OneDrive Upload Failed (HTTP %1): %2', HttpStatusCode, ResponseText);
        end;

        exit(true);
    end;

    local procedure SendPutRequest(UploadUrl: Text; FileInStream: InStream; AccessToken: SecretText; var HttpStatusCode: Integer; var ResponseText: Text): Boolean
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Content: HttpContent;
        ContentHeaders: HttpHeaders;
    begin
        Content.WriteFrom(FileInStream);
        Content.GetHeaders(ContentHeaders);
        ContentHeaders.Clear();
        ContentHeaders.Add('Content-Type', 'application/octet-stream');

        Client.DefaultRequestHeaders().Add('Authorization', SecretStrSubstNo('Bearer %1', AccessToken));

        Request.Method('PUT');
        Request.SetRequestUri(UploadUrl);
        Request.Content(Content);

        if not Client.Send(Request, Response) then
            Error('Network error while connecting to Microsoft Graph OneDrive API.');

        HttpStatusCode := Response.HttpStatusCode();
        Response.Content().ReadAs(ResponseText);
        exit(Response.IsSuccessStatusCode());
    end;

    [NonDebuggable]
    local procedure RefreshAccessToken(): SecretText
    var
        OneDriveSetup: Record "OneDrive Personal Setup";
        TypeHelper: Codeunit "Type Helper";
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        Content: HttpContent;
        ContentHeaders: HttpHeaders;
        RefreshToken: SecretText;
        EncodedClientSecret: SecretText;
        PrefixBody: Text;
        RequestBody: SecretText;
        NewAccessToken: SecretText;
        NewRefreshToken: SecretText;
        ResponseText: Text;
        JsonObj: JsonObject;
        JsonTok: JsonToken;
    begin
        OneDriveSetup.GetRecordOnce();
        OneDriveSetup.TestField("Client ID");

        if not IsolatedStorage.Get(RefreshTokenKeyTxt, DataScope::Module, RefreshToken) then
            Error('Hotmail OneDrive is not authorized yet. Open "OneDrive Personal Setup" and run "Authorize Hotmail Account".');

        EncodedClientSecret := GetEncodedClientSecret();

        PrefixBody :=
            'client_id=' + TypeHelper.UriEscapeDataString(DelChr(OneDriveSetup."Client ID", '<>', ' ')) +
            '&grant_type=refresh_token' +
            '&scope=Files.ReadWrite%20offline_access' +
            '&client_secret=';

        RequestBody := SecretStrSubstNo('%1%2&refresh_token=%3', PrefixBody, EncodedClientSecret, RefreshToken);

        Content.WriteFrom(RequestBody);
        Content.GetHeaders(ContentHeaders);
        ContentHeaders.Clear();
        ContentHeaders.Add('Content-Type', 'application/x-www-form-urlencoded');

        Request.Method('POST');
        Request.SetRequestUri(TokenEndpointUrlTxt);
        Request.Content(Content);

        if not Client.Send(Request, Response) then
            Error('Failed to reach Microsoft token endpoint to refresh OneDrive session.');

        Response.Content().ReadAs(ResponseText);
        if not Response.IsSuccessStatusCode() then
            Error('Failed to refresh Hotmail OneDrive token (HTTP %1): %2', Response.HttpStatusCode(), ResponseText);

        if not JsonObj.ReadFrom(ResponseText) then
            Error('Invalid JSON response from Microsoft token endpoint.');

        if JsonObj.Get('access_token', JsonTok) then begin
            NewAccessToken := JsonTok.AsValue().AsText();
            IsolatedStorage.Set(AccessTokenKeyTxt, NewAccessToken, DataScope::Module);
        end else
            Error('Token endpoint did not return an access_token.');

        if JsonObj.Get('refresh_token', JsonTok) then begin
            NewRefreshToken := JsonTok.AsValue().AsText();
            IsolatedStorage.Set(RefreshTokenKeyTxt, NewRefreshToken, DataScope::Module);
        end;

        exit(NewAccessToken);
    end;

    local procedure GetEncodedClientSecret(): SecretText
    var
        ClientSecret: SecretText;
    begin
        if not IsolatedStorage.Get(ClientSecretUrlEncodedKeyTxt, DataScope::Module, ClientSecret) then
            Error('Client Secret is not configured. Please enter it on the "OneDrive Personal Setup" page.');
        exit(ClientSecret);
    end;

    /// <summary>
    /// Downloads a file from Personal OneDrive into a TempBlob and triggers browser download,
    /// or writes the file stream into OutStream for further processing.
    /// </summary>
    procedure DownloadFileFromOneDrive(FolderName: Text; FileName: Text): Boolean
    var
        TempBlob: Codeunit "Temp Blob";
        FileInStream: InStream;
        FileOutStream: OutStream;
        CleanFileName: Text;
    begin
        CleanFileName := DelChr(FileName, '<>', '/\ ');
        if CleanFileName = '' then
            Error('File Name must be specified.');

        TempBlob.CreateOutStream(FileOutStream);
        if DownloadStreamFromOneDrive(FolderName, CleanFileName, FileOutStream) then begin
            TempBlob.CreateInStream(FileInStream);
            DownloadFromStream(FileInStream, '', '', '', CleanFileName);
            exit(true);
        end;

        exit(false);
    end;

    procedure DownloadStreamFromOneDrive(FolderName: Text; FileName: Text; var TargetOutStream: OutStream): Boolean
    var
        TypeHelper: Codeunit "Type Helper";
        AccessToken: SecretText;
        DownloadUrl: Text;
        HttpStatusCode: Integer;
        ErrorText: Text;
        CleanFolderName: Text;
        CleanFileName: Text;
    begin
        CleanFolderName := DelChr(FolderName, '<>', '/\ ');
        CleanFileName := DelChr(FileName, '<>', '/\ ');
        if (CleanFolderName = '') or (CleanFileName = '') then
            Error('Both Folder Name and File Name must be specified.');

        DownloadUrl := StrSubstNo(
            GraphUploadUrlTxt,
            TypeHelper.UriEscapeDataString(CleanFolderName),
            TypeHelper.UriEscapeDataString(CleanFileName));

        if not IsolatedStorage.Get(AccessTokenKeyTxt, DataScope::Module, AccessToken) then
            AccessToken := RefreshAccessToken()
        else
            if AccessToken.IsEmpty() then
                AccessToken := RefreshAccessToken();

        if not SendGetRequest(DownloadUrl, TargetOutStream, AccessToken, HttpStatusCode, ErrorText) then begin
            if HttpStatusCode = 401 then begin
                AccessToken := RefreshAccessToken();
                if SendGetRequest(DownloadUrl, TargetOutStream, AccessToken, HttpStatusCode, ErrorText) then
                    exit(true);
            end;
            if HttpStatusCode = 404 then
                Error('File "%1" was not found in OneDrive folder "/%2".', CleanFileName, CleanFolderName);

            Error('OneDrive Download Failed (HTTP %1): %2', HttpStatusCode, ErrorText);
        end;

        exit(true);
    end;

    local procedure SendGetRequest(DownloadUrl: Text; var TargetOutStream: OutStream; AccessToken: SecretText; var HttpStatusCode: Integer; var ErrorText: Text): Boolean
    var
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        FileInStream: InStream;
    begin
        Client.DefaultRequestHeaders().Add('Authorization', SecretStrSubstNo('Bearer %1', AccessToken));

        Request.Method('GET');
        Request.SetRequestUri(DownloadUrl);

        if not Client.Send(Request, Response) then
            Error('Network error while downloading from Microsoft Graph OneDrive API.');

        HttpStatusCode := Response.HttpStatusCode();
        if not Response.IsSuccessStatusCode() then begin
            Response.Content().ReadAs(ErrorText);
            exit(false);
        end;

        Response.Content().ReadAs(FileInStream);
        CopyStream(TargetOutStream, FileInStream);
        exit(true);
    end;

    /// <summary>
    /// Uploads an InStream to Personal OneDrive and returns the browser-openable OneDrive webUrl.
    /// </summary>
    procedure UploadStreamAndGetWebUrl(FolderName: Text; FileName: Text; FileInStream: InStream): Text
    var
        TypeHelper: Codeunit "Type Helper";
        AccessToken: SecretText;
        UploadUrl: Text;
        HttpStatusCode: Integer;
        ResponseText: Text;
        CleanFolderName: Text;
        CleanFileName: Text;
        JsonObj: JsonObject;
        JsonTok: JsonToken;
    begin
        CleanFolderName := DelChr(FolderName, '<>', '/\ ');
        CleanFileName := DelChr(FileName, '<>', '/\ ');
        if (CleanFolderName = '') or (CleanFileName = '') then
            Error('Both Folder Name and File Name must be specified.');

        UploadUrl := StrSubstNo(
            GraphUploadUrlTxt,
            TypeHelper.UriEscapeDataString(CleanFolderName),
            TypeHelper.UriEscapeDataString(CleanFileName));

        if not IsolatedStorage.Get(AccessTokenKeyTxt, DataScope::Module, AccessToken) then
            AccessToken := RefreshAccessToken()
        else
            if AccessToken.IsEmpty() then
                AccessToken := RefreshAccessToken();

        if not SendPutRequest(UploadUrl, FileInStream, AccessToken, HttpStatusCode, ResponseText) then
            if HttpStatusCode = 401 then begin
                AccessToken := RefreshAccessToken();
                FileInStream.ResetPosition();
                if not SendPutRequest(UploadUrl, FileInStream, AccessToken, HttpStatusCode, ResponseText) then
                    Error('OneDrive Upload Failed (HTTP %1): %2', HttpStatusCode, ResponseText);
            end else
                Error('OneDrive Upload Failed (HTTP %1): %2', HttpStatusCode, ResponseText);

        if JsonObj.ReadFrom(ResponseText) then
            if JsonObj.Get('webUrl', JsonTok) then
                exit(JsonTok.AsValue().AsText());

        // Fallback: fetch metadata explicitly if webUrl was not in PUT response
        exit(GetOneDriveWebUrl(CleanFolderName, CleanFileName));
    end;

    /// <summary>
    /// Queries Microsoft Graph for the live webUrl of an existing file in Personal OneDrive.
    /// </summary>
    procedure GetOneDriveWebUrl(FolderName: Text; FileName: Text): Text
    var
        TypeHelper: Codeunit "Type Helper";
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        AccessToken: SecretText;
        MetadataUrl: Text;
        ResponseText: Text;
        JsonObj: JsonObject;
        JsonTok: JsonToken;
    begin
        MetadataUrl := StrSubstNo(
            GraphUploadUrlTxt,
            TypeHelper.UriEscapeDataString(DelChr(FolderName, '<>', '/\ ')),
            TypeHelper.UriEscapeDataString(DelChr(FileName, '<>', '/\ ')));

        if not IsolatedStorage.Get(AccessTokenKeyTxt, DataScope::Module, AccessToken) then
            AccessToken := RefreshAccessToken();

        Client.DefaultRequestHeaders().Add('Authorization', SecretStrSubstNo('Bearer %1', AccessToken));
        Request.Method('GET');
        Request.SetRequestUri(MetadataUrl);

        if not Client.Send(Request, Response) then
            Error('Network error while retrieving OneDrive link.');

        if Response.HttpStatusCode() = 401 then begin
            AccessToken := RefreshAccessToken();
            Clear(Client);
            Clear(Request);
            Client.DefaultRequestHeaders().Add('Authorization', SecretStrSubstNo('Bearer %1', AccessToken));
            Request.Method('GET');
            Request.SetRequestUri(MetadataUrl);
            if not Client.Send(Request, Response) then
                Error('Network error while retrieving OneDrive link.');
        end;

        Response.Content().ReadAs(ResponseText);
        if not Response.IsSuccessStatusCode() then
            Error('Could not retrieve OneDrive link (HTTP %1): %2', Response.HttpStatusCode(), ResponseText);

        if JsonObj.ReadFrom(ResponseText) then
            if JsonObj.Get('webUrl', JsonTok) then
                exit(JsonTok.AsValue().AsText());

        Error('OneDrive did not return a webUrl for "%1".', FileName);
    end;

    /// <summary>
    /// Fetches all files from the OneDrive folder and attaches them directly to the target BC record
    /// inside the standard "Document Attachment" table (no staging table required).
    /// </summary>
    procedure SyncOneDriveFilesToRecordAttachments(FolderName: Text; TargetRecRef: RecordRef): Integer
    var
        DocAttachment: Record "Document Attachment";
        TypeHelper: Codeunit "Type Helper";
        FileMgt: Codeunit "File Management";
        TempBlob: Codeunit "Temp Blob";
        Client: HttpClient;
        Request: HttpRequestMessage;
        Response: HttpResponseMessage;
        AccessToken: SecretText;
        ListUrl: Text;
        ResponseText: Text;
        CleanFolderName: Text;
        JsonObj: JsonObject;
        ValueTok: JsonToken;
        ItemsArray: JsonArray;
        ItemTok: JsonToken;
        ItemObj: JsonObject;
        PropTok: JsonToken;
        ItemId: Text;
        FullFileName: Text;
        FileNameWithoutExt: Text;
        FileExt: Text;
        WebUrl: Text;
        FileOutStream: OutStream;
        FileInStream: InStream;
        ImportedCount: Integer;
    begin
        CleanFolderName := DelChr(FolderName, '<>', '/\ ');
        if CleanFolderName = '' then
            Error('Folder Name must be specified.');

        ListUrl := StrSubstNo(GraphListChildrenUrlTxt, TypeHelper.UriEscapeDataString(CleanFolderName));

        if not IsolatedStorage.Get(AccessTokenKeyTxt, DataScope::Module, AccessToken) then
            AccessToken := RefreshAccessToken()
        else
            if AccessToken.IsEmpty() then
                AccessToken := RefreshAccessToken();

        Client.DefaultRequestHeaders().Add('Authorization', SecretStrSubstNo('Bearer %1', AccessToken));
        Request.Method('GET');
        Request.SetRequestUri(ListUrl);

        if not Client.Send(Request, Response) then
            Error('Network error while listing files in OneDrive folder "/%1".', CleanFolderName);

        if Response.HttpStatusCode() = 401 then begin
            AccessToken := RefreshAccessToken();
            Clear(Client);
            Clear(Request);
            Client.DefaultRequestHeaders().Add('Authorization', SecretStrSubstNo('Bearer %1', AccessToken));
            Request.Method('GET');
            Request.SetRequestUri(ListUrl);
            if not Client.Send(Request, Response) then
                Error('Network error while listing files in OneDrive folder "/%1".', CleanFolderName);
        end;

        Response.Content().ReadAs(ResponseText);
        if not Response.IsSuccessStatusCode() then
            Error('Failed to list OneDrive files (HTTP %1): %2', Response.HttpStatusCode(), ResponseText);

        if not JsonObj.ReadFrom(ResponseText) then
            Error('Invalid JSON response from OneDrive.');

        if not JsonObj.Get('value', ValueTok) then
            exit(0);

        ItemsArray := ValueTok.AsArray();

        foreach ItemTok in ItemsArray do begin
            ItemObj := ItemTok.AsObject();

            // Only process files (skip subfolders)
            if ItemObj.Get('file', PropTok) then begin
                ItemId := GetJsonText(ItemObj, 'id');
                FullFileName := GetJsonText(ItemObj, 'name');
                WebUrl := GetJsonText(ItemObj, 'webUrl');

                if (ItemId <> '') and (FullFileName <> '') then begin
                    FileExt := FileMgt.GetExtension(FullFileName);
                    FileNameWithoutExt := FileMgt.GetFileNameWithoutExtension(FullFileName);

                    // Skip if this exact file is already attached to this specific record
                    if not IsAlreadyAttachedToRecord(TargetRecRef, FileNameWithoutExt, FileExt) then begin
                        Clear(TempBlob);
                        TempBlob.CreateOutStream(FileOutStream);

                        if DownloadItemByIdToStream(ItemId, FileOutStream) then begin
                            TempBlob.CreateInStream(FileInStream);

                            if TargetRecRef.Number() = 0 then
                                Error('The target record reference is empty. Please save the record before attaching files.');
                            // Save directly into standard Document Attachment table
                            Clear(DocAttachment);
                            DocAttachment.Init();
                            DocAttachment.SaveAttachmentFromStream(FileInStream, TargetRecRef, FullFileName);

                            // Store OneDrive metadata on the newly created Document Attachment row
                            if FindLatestAttachmentForRecord(TargetRecRef, FileNameWithoutExt, FileExt, DocAttachment) then begin
                                DocAttachment."OneDrive File Name" := CopyStr(FullFileName, 1, MaxStrLen(DocAttachment."OneDrive File Name"));
                                DocAttachment."OneDrive Web URL" := CopyStr(WebUrl, 1, MaxStrLen(DocAttachment."OneDrive Web URL"));
                                DocAttachment.Modify(true);
                            end;

                            ImportedCount += 1;
                        end;
                    end;
                end;
            end;
        end;

        exit(ImportedCount);
    end;

    local procedure IsAlreadyAttachedToRecord(TargetRecRef: RecordRef; FileNameNoExt: Text; FileExt: Text): Boolean
    var
        DocAttachment: Record "Document Attachment";
    begin
        exit(FindLatestAttachmentForRecord(TargetRecRef, FileNameNoExt, FileExt, DocAttachment));
    end;

    local procedure FindLatestAttachmentForRecord(TargetRecRef: RecordRef; FileNameNoExt: Text; FileExt: Text; var DocAttachment: Record "Document Attachment"): Boolean
    var
        DocTypeFieldRef: FieldRef;
        NoFieldRef: FieldRef;
    begin
        DocAttachment.Reset();
        DocAttachment.SetRange("Table ID", TargetRecRef.Number());

        // Handle documents with Document Type & No. (e.g., Sales Header, Purchase Header)
        if TargetRecRef.Number() in [Database::"Sales Header", Database::"Purchase Header"] then begin
            DocTypeFieldRef := TargetRecRef.Field(1); // Field 1 is "Document Type"
            NoFieldRef := TargetRecRef.Field(3);      // Field 3 is "No."
            DocAttachment.SetRange("Document Type", DocTypeFieldRef.Value());
            DocAttachment.SetRange("No.", Format(NoFieldRef.Value()));
        end else
            // Handle master/posted records where Field 1 is "No." (Customer, Vendor, Item, Sales Invoice Header)
            if TargetRecRef.FieldExist(1) then begin
                NoFieldRef := TargetRecRef.Field(1);
                DocAttachment.SetRange("No.", Format(NoFieldRef.Value()));
            end;

        DocAttachment.SetRange("File Name", CopyStr(FileNameNoExt, 1, MaxStrLen(DocAttachment."File Name")));
        DocAttachment.SetRange("File Extension", CopyStr(FileExt, 1, MaxStrLen(DocAttachment."File Extension")));
        exit(DocAttachment.FindLast());
    end;

    local procedure DownloadItemByIdToStream(ItemId: Text; var TargetOutStream: OutStream): Boolean
    var
        TypeHelper: Codeunit "Type Helper";
        AccessToken: SecretText;
        DownloadUrl: Text;
        HttpStatusCode: Integer;
        ErrorText: Text;
    begin
        DownloadUrl := StrSubstNo(GraphDownloadByIdUrlTxt, TypeHelper.UriEscapeDataString(ItemId));

        if not IsolatedStorage.Get(AccessTokenKeyTxt, DataScope::Module, AccessToken) then
            AccessToken := RefreshAccessToken();

        if not SendGetRequest(DownloadUrl, TargetOutStream, AccessToken, HttpStatusCode, ErrorText) then begin
            if HttpStatusCode = 401 then begin
                AccessToken := RefreshAccessToken();
                if SendGetRequest(DownloadUrl, TargetOutStream, AccessToken, HttpStatusCode, ErrorText) then
                    exit(true);
            end;
            Error('Failed to download OneDrive item %1 (HTTP %2): %3', ItemId, HttpStatusCode, ErrorText);
        end;

        exit(true);
    end;

    local procedure GetJsonText(JObj: JsonObject; PropName: Text): Text
    var
        JTok: JsonToken;
    begin
        if JObj.Get(PropName, JTok) then
            if JTok.IsValue() then
                if not JTok.AsValue().IsNull() then
                    exit(JTok.AsValue().AsText());
        exit('');
    end;

    /// <summary>
    /// Fetches the latest edited file from Personal OneDrive and updates the binary Media
    /// inside the existing Business Central Document Attachment record.
    /// </summary>
    procedure UpdateAttachmentFromOneDrive(FolderName: Text; var DocAttachment: Record "Document Attachment"): Boolean
    var
        TempBlob: Codeunit "Temp Blob";
        FileOutStream: OutStream;
        FileInStream: InStream;
        FullFileName: Text;
    begin
        DocAttachment.TestField("OneDrive File Name");

        TempBlob.CreateOutStream(FileOutStream);
        if not DownloadStreamFromOneDrive(FolderName, DocAttachment."OneDrive File Name", FileOutStream) then
            exit(false);

        TempBlob.CreateInStream(FileInStream);

        FullFileName := StrSubstNo('%1.%2', DocAttachment."File Name", DocAttachment."File Extension");

        // Replace the existing Media stream on the Document Attachment record
        Clear(DocAttachment."Document Reference ID");
        DocAttachment."Document Reference ID".ImportStream(FileInStream, FullFileName);
        DocAttachment.Modify(true);

        exit(true);
    end;
}