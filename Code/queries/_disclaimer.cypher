// The disclaimer every user-facing query returns as its last column. One constant, one wording, so no surface can
// quietly drift into sounding more certain than the data is.
// R440: the project is experimental research. It is not clinically validated, it is not a medical device, and it must
// never be read as advice about whether a combination is safe to take.
WITH 'Experimental research tool. Not clinically validated. Not medical advice. Do not use to decide whether a medicine is safe for you or anyone else.' AS disclaimer
RETURN disclaimer;
