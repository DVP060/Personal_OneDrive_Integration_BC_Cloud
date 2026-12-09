codeunit 50301 "OneDrive Install"
{
    Subtype = Install;

    trigger OnInstallAppPerDatabase()
    begin
        EnableHttpClientRequests();
    end;

    local procedure EnableHttpClientRequests()
    var
        NAVAppSetting: Record "NAV App Setting";
        CurrentAppInfo: ModuleInfo;
    begin
        NavApp.GetCurrentModuleInfo(CurrentAppInfo);

        if NAVAppSetting.Get(CurrentAppInfo.Id()) then begin
            if not NAVAppSetting."Allow HttpClient Requests" then begin
                NAVAppSetting."Allow HttpClient Requests" := true;
                NAVAppSetting.Modify(true);
            end;
        end else begin
            NAVAppSetting.Init();
            NAVAppSetting."App ID" := CurrentAppInfo.Id();
            NAVAppSetting."Allow HttpClient Requests" := true;
            NAVAppSetting.Insert(true);
        end;
    end;
}
