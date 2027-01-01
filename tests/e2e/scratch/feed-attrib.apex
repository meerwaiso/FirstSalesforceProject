// AC2-Attribution 582: Wann entstand das letzte CLI-FeedItem?
// Migrationslauf war 04:01:56 CET (03:01:56 UTC). Wenn das neuere
// FeedItem VOR dem Lauf liegt, hat die Migration nichts erzeugt.
Id mir = UserInfo.getUserId();
List<FeedItem> recent = [SELECT Id, CreatedDate, Body FROM FeedItem
                         WHERE ParentId = :mir ORDER BY CreatedDate DESC LIMIT 3];
for (FeedItem f : recent) {
    String body = f.Body == null ? '-' : f.Body.length() > 80 ? f.Body.substring(0, 80) : f.Body;
    System.debug('582_FEED_ITEM|' + f.CreatedDate + '|' + body);
}
System.debug('DONE582_FEEDATTRIB');