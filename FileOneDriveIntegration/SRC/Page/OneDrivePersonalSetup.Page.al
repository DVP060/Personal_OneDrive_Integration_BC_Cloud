page 50300 "OneDrive Personal Setup"
{
    PageType = Card;
    SourceTable = "OneDrive Personal Setup";
    Caption = 'OneDrive Personal Setup';
    InsertAllowed = false;
    DeleteAllowed = false;
    UsageCategory = Administration;
    ApplicationArea = All;

    layout
    {
        area(Content)
        {
            group(General)
            {
                Caption = 'Microsoft Entra App Registration';

                field("Client ID"; Rec."Client ID")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies the Application (client) ID from Microsoft Entra Admin Center.';
                }
                field(ClientSecretField; ClientSecretInputTxt)
                {
                    ApplicationArea = All;
                    Caption = 'Client Secret';
                    ExtendedDatatype = Masked;
                    ToolTip = 'Specifies the Client Secret Value from Microsoft Entra Admin Center.';

                    trigger OnValidate()
                    var
                        OneDriveMgt: Codeunit "OneDrive Personal Integration";
                    begin
                        if ClientSecretInputTxt <> '***' then begin
                            OneDriveMgt.SaveClientSecret(ClientSecretInputTxt);
                            UpdateStatusIndicators();
                        end;
                    end;
                }
                field("Redirect URL"; Rec."Redirect URL")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies the OAuthLanding.htm URL matching your Entra App Registration.';
                }
                field("Default Folder Name"; Rec."Default Folder Name")
                {
                    ApplicationArea = All;
                    ToolTip = 'Specifies the target folder inside your personal Hotmail OneDrive.';
                }
                field(ConnectionStatus; ConnectionStatusTxt)
                {
                    ApplicationArea = All;
                    Caption = 'Connection Status';
                    Editable = false;
                    ToolTip = 'Shows whether a valid Refresh Token is stored for your Hotmail account.';
                }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(AuthorizeAccount)
            {
                ApplicationArea = All;
                Caption = 'Authorize Hotmail Account';
                Image = LinkAccount;
                Promoted = true;
                PromotedCategory = Process;
                ToolTip = 'Opens the Microsoft login prompt to connect your personal Hotmail/Outlook OneDrive.';

                trigger OnAction()
                var
                    OneDriveMgt: Codeunit "OneDrive Personal Integration";
                begin
                    OneDriveMgt.AuthorizeHotmailAccount();
                    UpdateStatusIndicators();
                end;
            }
            action(TestUpload)
            {
                ApplicationArea = All;
                Caption = 'Test File Upload';
                Image = ExportFile;
                Promoted = true;
                PromotedCategory = Process;
                ToolTip = 'Uploads a sample text file to verify the Hotmail OneDrive connection.';

                trigger OnAction()
                var
                    OneDriveMgt: Codeunit "OneDrive Personal Integration";
                    TempBlob: Codeunit "Temp Blob";
                    FileOutStream: OutStream;
                    FileInStream: InStream;
                begin
                    Rec.TestField("Default Folder Name");

                    TempBlob.CreateOutStream(FileOutStream, TextEncoding::UTF8);
                    FileOutStream.WriteText('Business Central to Personal Hotmail OneDrive test succeeded at ' + Format(CurrentDateTime));
                    TempBlob.CreateInStream(FileInStream, TextEncoding::UTF8);

                    if OneDriveMgt.UploadStreamToOneDrive(Rec."Default Folder Name", 'BC_Connection_Test.txt', FileInStream) then
                        Message('Test file "BC_Connection_Test.txt" uploaded to OneDrive folder "/%1".', Rec."Default Folder Name");
                end;
            }

            action(DownloadQuoteAttachmentFromOneDrive)
            {
                ApplicationArea = All;
                Caption = 'Download Attachment from OneDrive';
                Image = Download;
                Promoted = true;
                PromotedCategory = Process;
                ToolTip = 'Fetches the stored file from your personal Hotmail OneDrive and downloads it.';

                trigger OnAction()
                var
                    OneDriveSetup: Record "OneDrive Personal Setup";
                    OneDriveMgt: Codeunit "OneDrive Personal Integration";
                begin
                    OneDriveSetup.GetRecordOnce();
                    OneDriveSetup.TestField("Default Folder Name");

                    OneDriveMgt.DownloadFileFromOneDrive(OneDriveSetup."Default Folder Name", 'BC_Connection_Test.txt');
                end;
            }
        }
    }

    var
        ClientSecretInputTxt: Text;
        ConnectionStatusTxt: Text;

    trigger OnOpenPage()
    begin
        Rec.GetRecordOnce();
        UpdateStatusIndicators();
    end;

    local procedure UpdateStatusIndicators()
    var
        OneDriveMgt: Codeunit "OneDrive Personal Integration";
    begin
        if OneDriveMgt.HasClientSecret() then
            ClientSecretInputTxt := '***'
        else
            ClientSecretInputTxt := '';

        if OneDriveMgt.IsConnected() then
            ConnectionStatusTxt := 'Connected (Refresh Token Stored)'
        else
            ConnectionStatusTxt := 'Not Connected';
    end;
}