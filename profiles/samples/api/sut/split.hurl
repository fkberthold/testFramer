# Runs against a stood-up service. Pass the base URL as --variable base=...
GET {{base}}/split?total=10.00&people=3
HTTP 200
[Asserts]
jsonpath "$.shares" count == 3
jsonpath "$.shares[0]" == "3.34"

GET {{base}}/split?total=ten&people=3
HTTP 400
[Asserts]
jsonpath "$.error" contains "not an amount"
