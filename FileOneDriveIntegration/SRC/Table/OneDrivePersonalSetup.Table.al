table 50300 "OneDrive Personal Setup"
{
    Caption = 'OneDrive Personal Setup';
    DataClassification = CustomerContent;

    fields
    {
        field(1; "Primary Key"; Code[10])
        {
            Caption = 'Primary Key';
            DataClassification = SystemMetadata;
        }
        field(2; "Client ID"; Text[100])
        {
            Caption = 'Client ID';
            DataClassification = OrganizationIdentifiableInformation;
        }
        field(3; "Redirect URL"; Text[250])
        {
            Caption = 'Redirect URL';
            DataClassification = SystemMetadata;
        }
        field(4; "Default Folder Name"; Text[100])
        {
            Caption = 'Default OneDrive Folder';
            DataClassification = CustomerContent;
        }
    }

    keys
    {
        key(PK; "Primary Key")
        {
            Clustered = true;
        }
    }

    procedure GetRecordOnce()
    begin
        if not Get() then begin
            Init();
            "Redirect URL" := 'https://businesscentral.dynamics.com/OAuthLanding.htm';
            "Default Folder Name" := 'BusinessCentral_Files';
            Insert();
        end;
    end;
}