tableextension 50300 "Doc Attachment OneDrive Ext" extends "Document Attachment"
{
    fields
    {
        field(50300; "OneDrive Web URL"; Text[2048])
        {
            Caption = 'OneDrive Web URL';
            DataClassification = CustomerContent;
            Editable = false;
        }
        field(50301; "OneDrive File Name"; Text[250])
        {
            Caption = 'OneDrive File Name';
            DataClassification = CustomerContent;
            Editable = false;
        }
    }
}
