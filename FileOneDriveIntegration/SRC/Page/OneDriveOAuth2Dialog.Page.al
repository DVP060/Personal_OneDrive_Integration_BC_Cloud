page 50301 "OneDrive OAuth2 Dialog"
{
    PageType = StandardDialog;
    Caption = 'Sign in to Hotmail OneDrive';
    Extensible = false;

    layout
    {
        area(Content)
        {
            usercontrol(OAuthIntegration; OAuthControlAddIn)
            {
                ApplicationArea = All;

                trigger AuthorizationCodeRetrieved(code: Text)
                begin
                    AuthCode := GetPropertyFromCode(code, 'code');
                    AuthError := GetPropertyFromCode(code, 'error');
                    AuthErrorDescription := GetPropertyFromCode(code, 'error_description');
                    CurrPage.Close();
                end;

                trigger AuthorizationErrorOccurred(error: Text; desc: Text)
                begin
                    AuthError := error;
                    AuthErrorDescription := desc;
                    CurrPage.Close();
                end;

                trigger ControlAddInReady()
                begin
                    CurrPage.OAuthIntegration.StartAuthorization(AuthUrlTxt);
                end;
            }
        }
    }

    var
        AuthUrlTxt: Text;
        AuthCode: Text;
        AuthError: Text;
        AuthErrorDescription: Text;

    procedure SetAuthUrl(NewAuthUrl: Text)
    begin
        AuthUrlTxt := NewAuthUrl;
    end;

    procedure GetAuthResult(var OutAuthCode: Text; var OutError: Text)
    begin
        OutAuthCode := AuthCode;
        if AuthError <> '' then
            OutError := StrSubstNo('%1: %2', AuthError, AuthErrorDescription);
    end;

    local procedure GetPropertyFromCode(CodeTxt: Text; PropName: Text): Text
    var
        Pos: Integer;
        SubStr: Text;
    begin
        Pos := StrPos(CodeTxt, PropName + '=');
        if Pos = 0 then
            exit('');
        SubStr := CopyStr(CodeTxt, Pos + StrLen(PropName) + 1);
        Pos := StrPos(SubStr, '&');
        if Pos > 0 then
            exit(CopyStr(SubStr, 1, Pos - 1));
        exit(SubStr);
    end;
}