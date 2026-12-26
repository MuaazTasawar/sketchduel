/// "1 win", "2 wins".
String countOf(int count, String noun) =>
    '$count $noun${count == 1 ? '' : 's'}';
