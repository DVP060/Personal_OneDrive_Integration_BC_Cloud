pageextension 50300 "Doc Attachment OneDrive Ext" extends "Document Attachment Details"
{
    layout
    {
        addafter("File Type")
        {
            field("OneDrive File Name"; Rec."OneDrive File Name")
            {
                ApplicationArea = All;
                ToolTip = 'Specifies the value of the OneDrive File Name field.', Comment = '%';
            }
            field("OneDrive Web URL"; Rec."OneDrive Web URL")
            {
                ApplicationArea = All;
                ToolTip = 'Specifies the value of the OneDrive Web URL field.', Comment = '%';
                ExtendedDatatype = URL;
            }
        }
    }

    actions
    {
        addlast(Processing)
        {
            action(OpenInPersonalOneDrive)
            {
                ApplicationArea = All;
                Caption = 'Open in Personal OneDrive';
                Image = Cloud;
                Promoted = true;
                PromotedCategory = Process;
                PromotedIsBig = true;
                ToolTip = 'Uploads the attachment to your personal Hotmail OneDrive (if not already uploaded) and opens it in your browser.';

                trigger OnAction()
                var
                    OneDriveSetup: Record "OneDrive Personal Setup";
                    OneDriveMgt: Codeunit "OneDrive Personal Integration";
                    TempBlob: Codeunit "Temp Blob";
                    FileOutStream: OutStream;
                    FileInStream: InStream;
                    TargetFileName: Text[250];
                    WebUrl: Text;
                    UpdateConfirmQst: Label 'The file "%1" has been opened in your personal OneDrive.\Once you finish editing and saving it in OneDrive, click Yes to update the attachment in Business Central.', Comment = '%1 = File Name';
                begin
                    Rec.TestField("File Name");

                    // 1. If already uploaded to OneDrive, open the saved webUrl immediately
                    if Rec."OneDrive Web URL" <> '' then begin
                        Hyperlink(Rec."OneDrive Web URL");
                        exit;
                    end;

                    // 2. Otherwise, export the attachment stream and upload it to Hotmail OneDrive
                    if not Rec."Document Reference ID".HasValue() then
                        Error('Attachment "%1" has no file content to upload.', Rec."File Name");

                    OneDriveSetup.GetRecordOnce();
                    OneDriveSetup.TestField("Default Folder Name");

                    TempBlob.CreateOutStream(FileOutStream);
                    Rec."Document Reference ID".ExportStream(FileOutStream);
                    TempBlob.CreateInStream(FileInStream);

                    // Build a unique file name using ID, Document No., Line/ID, and File Name
                    if Rec."No." <> '' then
                        TargetFileName := CopyStr(
                            StrSubstNo('%1_%2_%3.%4', Rec."No.", Rec.ID, Rec."File Name", Rec."File Extension"),
                            1,
                            MaxStrLen(Rec."OneDrive File Name"))
                    else
                        TargetFileName := CopyStr(
                            StrSubstNo('%1_%2.%3', Rec.ID, Rec."File Name", Rec."File Extension"),
                            1,
                            MaxStrLen(Rec."OneDrive File Name"));

                    WebUrl := OneDriveMgt.UploadStreamAndGetWebUrl(
                        OneDriveSetup."Default Folder Name",
                        TargetFileName,
                        FileInStream);

                    Rec."OneDrive File Name" := TargetFileName;
                    Rec."OneDrive Web URL" := CopyStr(WebUrl, 1, MaxStrLen(Rec."OneDrive Web URL"));
                    Rec.Modify(true);

                    // 3. Open the file directly in your personal OneDrive browser tab
                    Hyperlink(WebUrl);

                    // 3. Prompt Business Central user to sync edited changes back once saved in OneDrive
                    if Confirm(UpdateConfirmQst, true, Rec."File Name") then
                        if OneDriveMgt.UpdateAttachmentFromOneDrive(OneDriveSetup."Default Folder Name", Rec) then begin
                            CurrPage.Update(false);
                            Message('Attachment "%1" has been updated in Business Central with your OneDrive edits.', Rec."File Name");
                        end;
                end;
            }
            action(FetchOneDriveFilesToAttachments)
            {
                ApplicationArea = All;
                Caption = 'Fetch Attachments from OneDrive';
                Image = Import;
                Promoted = true;
                PromotedCategory = Process;
                ToolTip = 'Downloads all new files from your Hotmail OneDrive folder and saves them directly into this Sales Quote''s Attachments.';

                trigger OnAction()
                var
                    OneDriveSetup: Record "OneDrive Personal Setup";
                    OneDriveMgt: Codeunit "OneDrive Personal Integration";
                    ParentRecRef: RecordRef;
                    ImportedCount: Integer;
                begin
                    OneDriveSetup.GetRecordOnce();
                    OneDriveSetup.TestField("Default Folder Name");

                    // Resolve the actual parent record (Customer, Sales Quote, etc.) from page filters
                    if not GetParentRecordRef(ParentRecRef) then
                        Error('Could not identify the parent record. Please save the parent record before fetching attachments.');

                    ImportedCount := OneDriveMgt.SyncOneDriveFilesToRecordAttachments(
                        OneDriveSetup."Default Folder Name",
                        ParentRecRef);

                    CurrPage.Update(false);
                    Message('%1 new attachment(s) fetched from OneDrive.', ImportedCount);
                end;
            }
        }
    }
    local procedure GetParentRecordRef(var ParentRecRef: RecordRef): Boolean
    var
        FieldRefVar: FieldRef;
        TableId: Integer;
        DocTypeInt: Integer;
        DocNo: Code[20];
        TableIdFilter: Text;
        DocTypeFilter: Text;
        NoFilter: Text;
    begin
        // Read the filters set by the calling card (Customer Card, Sales Quote, etc.)
        TableIdFilter := Rec.GetFilter("Table ID");
        if (TableIdFilter = '') or not Evaluate(TableId, TableIdFilter) or (TableId = 0) then
            exit(false);

        NoFilter := Rec.GetFilter("No.");
        if NoFilter = '' then
            exit(false);
        DocNo := CopyStr(NoFilter, 1, MaxStrLen(DocNo));

        ParentRecRef.Open(TableId);

        // Handle Document tables (Sales Header, Purchase Header) where PK is "Document Type" (Field 1) + "No." (Field 3)
        if TableId in [Database::"Sales Header", Database::"Purchase Header"] then begin
            DocTypeFilter := Rec.GetFilter("Document Type");
            if (DocTypeFilter = '') or not Evaluate(DocTypeInt, DocTypeFilter) then begin
                ParentRecRef.Close();
                exit(false);
            end;

            FieldRefVar := ParentRecRef.Field(1);
            FieldRefVar.SetRange(DocTypeInt);

            FieldRefVar := ParentRecRef.Field(3);
            FieldRefVar.SetRange(DocNo);
        end else begin
            // Handle Master/Posted tables (Customer, Vendor, Item, Sales Invoice Header) where PK Field 1 is "No."
            FieldRefVar := ParentRecRef.Field(1);
            FieldRefVar.SetRange(DocNo);
        end;

        if not ParentRecRef.FindFirst() then begin
            ParentRecRef.Close();
            exit(false);
        end;

        exit(true);
    end;
}

