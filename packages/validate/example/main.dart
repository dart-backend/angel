import 'package:angel3_validate/angel3_validate.dart';

void main() {
  var bio = Validator({
    'age*': [isInt, greaterThanOrEqualTo(0)],
    'birthYear*': isInt,
    'countryOfOrigin': isString,
  });

  var book = Validator({
    'title*': isString,
    'year*': [
      isNum,
      // A function of your own must return a `bool`, not `dynamic`.
      (dynamic year) => year is num && year <= DateTime.now().year,
    ],
  });

  var author = Validator(
    {
      'bio*': bio,
      'books*': [isList, everyElement(book)],
    },
    defaultValues: {'books': []},
  );

  var result = author.check({
    'bio': {'age': 42, 'birthYear': 1984},
    'books': [
      {'title': 'A Book', 'year': 2020},
    ],
  });
  print(result.data);

  // The errors of data that is not valid.
  print(author.check({'bio': {}}).errors);
}
