public class CustomerDuplicateRow {

    // One pair of customers that look like the same company (SCRUM-497 ADR-6).
    // a-side = the saved / edited / imported customer, b-side = the found existing one.
    public Id aId;
    public String aName;
    public String aCity;
    public String aWeb;
    public Id bId;
    public String bName;
    public String bCity;
    public String bWeb;
    public String reason;   // 'NAME_CITY' | 'WEBSITE'
}
