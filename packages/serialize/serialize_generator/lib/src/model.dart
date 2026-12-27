part of 'serialize_generator.dart';

/// Generates the class of each model annotated with [Serializable].
class JsonModelGenerator extends GeneratorForAnnotation<Serializable> {
  /// Creates the generator.
  const JsonModelGenerator();

  @override
  Future<String> generateForAnnotatedElement(
    Element element,
    ConstantReader annotation,
    BuildStep buildStep,
  ) async {
    if (element.kind != ElementKind.CLASS) {
      throw 'Only classes can be annotated with a @Serializable() annotation.';
    }
    _checkGeneratedName(element as ClassElement);
    // Reported by this builder, which every model runs, of the builders that
    // read them.
    readSerializers(annotation, report: true);

    var ctx = await buildContext(
      element,
      annotation,
      buildStep,
      buildStep.resolver,
      true,
    );

    if (ctx == null) {
      log.fine('Invalid builder context');
      throw 'Invalid builder context';
    }

    // The generated class extends the model class, so it calls the model's
    // unnamed constructor.
    if (element.unnamedConstructor == null && !shouldBeConstant(ctx)) {
      throw InvalidGenerationSourceError(
        'The model class ${element.name} needs an unnamed constructor, as the '
        'generated class ${ctx.modelClassNameRecase.pascalCase} extends it; '
        'add `${element.name}();`.',
        element: element,
      );
    }

    var lib = Library((b) {
      generateClass(ctx, b, annotation);
    });

    var buf = lib.accept(DartEmitter(useNullSafetySyntax: true));
    return buf.toString();
  }

  /// Throws an [InvalidGenerationSourceError] if another model class of the
  /// library of [clazz] has the generated class of the same name, as
  /// `_User_Info` and `_UserInfo` of `UserInfo`, which would be declared
  /// twice.
  static void _checkGeneratedName(ClassElement clazz) {
    var name = generatedClassNameOf(clazz.name ?? '');
    for (var other in clazz.library.classes) {
      if (other == clazz ||
          !serializableTypeChecker.hasAnnotationOf(other) ||
          generatedClassNameOf(other.name ?? '') != name) {
        continue;
      }
      throw InvalidGenerationSourceError(
        'The model classes ${clazz.name} and ${other.name} both generate the '
        'class $name; rename one of them.',
        element: clazz,
      );
    }
  }

  /// Generate an extended model class.
  void generateClass(
    BuildContext ctx,
    LibraryBuilder file,
    ConstantReader annotation,
  ) {
    file.body.add(
      Class((clazz) {
        //log.fine('Generate Class: ${ctx.modelClassNameRecase.pascalCase}');
        clazz
          ..name = ctx.modelClassNameRecase.pascalCase
          ..annotations.add(refer('generatedSerializable'));

        for (var ann in ctx.includeAnnotations) {
          clazz.annotations.add(convertObject(ann, library: ctx.clazz.library));
        }

        if (shouldBeConstant(ctx)) {
          clazz.implements.add(Reference(ctx.originalClassName));
        } else {
          clazz.extend = Reference(ctx.originalClassName);
        }

        //if (ctx.importsPackageMeta)
        //  clazz.annotations.add(CodeExpression(Code('immutable')));

        // Generate the fields for the class
        for (var field in ctx.fields) {
          //log.fine('Generate Field: ${field.name}');

          clazz.fields.add(
            Field((b) {
              b
                ..name = field.name
                //..modifier = FieldModifier.final$
                //..annotations.add(CodeExpression(Code('override')))
                ..annotations.add(refer('override'))
                ..type = convertTypeReference(
                  field.type,
                  library: ctx.clazz.library,
                );

              // Fields should only be forced-final if the original field has no setter.
              //log.fine('Final: ${field.isFinal}');
              //if (field.setter == null && field is! ShimFieldImpl) {
              //if (field.isFinal) {
              //  b.modifier = FieldModifier.final$;
              //}

              for (var el in [field.getter, field]) {
                if (el is FieldElement) {
                  b.docs.addAll(el.documentationComment?.split('\n') ?? []);
                } else if (el is GetterElement) {
                  b.docs.addAll(el.documentationComment?.split('\n') ?? []);
                }
              }
            }),
          );
        }

        generateConstructor(ctx, clazz, file);
        generateCopyWithMethod(ctx, clazz, file);
        generateEqualsOperator(ctx, clazz, file);
        generateHashCode(ctx, clazz);
        generateToString(ctx, clazz);

        // Generate toJson() method if necessary
        if (readSerializers(annotation).contains(Serializers.json)) {
          clazz.methods.add(
            Method((method) {
              method
                ..name = 'toJson'
                ..returns = Reference('Map<String, dynamic>')
                ..body = Code('return ${clazz.name}Serializer.toMap(this);');
            }),
          );
        }
      }),
    );
  }

  /// Whether the generated class can have a `const` constructor.
  bool shouldBeConstant(BuildContext ctx) {
    // Check if all fields are without a getter
    return !isAssignableToModel(ctx.clazz.thisType) &&
        ctx.clazz.fields.every(
          (f) => f.getter?.isAbstract != false && f.setter?.isAbstract != false,
        );
  }

  /// Generate a constructor with named parameters.
  void generateConstructor(
    BuildContext ctx,
    ClassBuilder clazz,
    LibraryBuilder file,
  ) {
    clazz.constructors.add(
      Constructor((constructor) {
        // Add all `super` params
        //constructor.constant = (ctx.clazz.unnamedConstructor?.isConst == true ||
        //        shouldBeConstant(ctx)) &&
        //    ctx.fields.every((f) {
        //      return f.setter == null && f is! ShimFieldImpl;
        //    });

        // Those of a field are given by its named parameter, below.
        for (var param in ctx.ownConstructorParameters) {
          (param.isNamed
                  ? constructor.optionalParameters
                  : constructor.requiredParameters)
              .add(_constructorParameter(ctx, param));
        }

        // Generate intializers
        for (var field in ctx.fields) {
          if (!shouldBeConstant(ctx) && isListOrMapType(field.type)) {
            var typeName =
                const TypeChecker.typeNamed(List)
                    .isAssignableFromType(field.type)
                ? 'List'
                : 'Map';
            String? defaultValue = typeName == 'List' ? '[]' : '{}';

            var existingDefault = ctx.defaults[field.name];
            if (existingDefault != null) {
              defaultValue = dartObjectToString(existingDefault);
            }

            if (field.type.nullabilitySuffix != NullabilitySuffix.question) {
              constructor.initializers.add(
                Code('''
              ${field.name} =
                $typeName.unmodifiable(${field.name})'''),
              );
            } else {
              constructor.initializers.add(
                Code('''
              ${field.name} =
                $typeName.unmodifiable(${field.name} ?? $defaultValue)'''),
              );
            }
          }
        }

        // Generate the parameters for the constructor
        for (var field in ctx.fields) {
          //log.fine('Contructor Field: ${field.name}');

          constructor.optionalParameters.add(
            Parameter((b) {
              b
                ..toThis = shouldBeConstant(ctx)
                ..name = field.name!
                ..named = true;

              var existingDefault = ctx.defaults[field.name];

              if (existingDefault != null) {
                var d = dartObjectToString(existingDefault);
                if (d != null) {
                  b.defaultTo = Code(d);
                }
              }

              //log.fine(
              //    'Constructor => ${field.name} ${field.type.nullabilitySuffix}');
              if (!isListOrMapType(field.type)) {
                b.toThis = true;
              } else if (isListType(field.type)) {
                if (!b.toThis) {
                  b.type = convertTypeReference(
                    field.type,
                    library: ctx.clazz.library,
                  );
                }

                // Get the default if presence
                var existingDefault = ctx.defaults[field.name];
                if (existingDefault != null) {
                  var defaultValue = dartObjectToString(existingDefault);
                  b.defaultTo = Code('$defaultValue');
                } else {
                  b.defaultTo = Code('const []');
                }
              } else if (!b.toThis) {
                b.type = convertTypeReference(
                  field.type,
                  library: ctx.clazz.library,
                );
              } else {
                log.fine('Contructor: ${field.name} pass through');
              }

              if ((ctx.requiredFields.containsKey(field.name) ||
                      field.type.nullabilitySuffix !=
                          NullabilitySuffix.question) &&
                  b.defaultTo == null) {
                //b.annotations.add(CodeExpression(Code('required')));
                b.required = true;
              }
            }),
          );
        }

        if (ctx.constructorParameters.isNotEmpty) {
          if (!shouldBeConstant(ctx) ||
              ctx.clazz.unnamedConstructor?.isConst == true) {
            constructor.initializers.add(Code('super(${ctx.superArguments})'));
          }
        }
      }),
    );
  }

  /// Generate a `copyWith` method.
  void generateCopyWithMethod(
    BuildContext ctx,
    ClassBuilder clazz,
    LibraryBuilder file,
  ) {
    clazz.methods.add(
      Method((method) {
        method
          ..name = 'copyWith'
          ..returns = ctx.modelClassType;

        // The parameters of the model's constructor that are not of a field,
        // which the model need not keep, so they are given again.
        for (var param in ctx.ownConstructorParameters) {
          (param.isNamed
                  ? method.optionalParameters
                  : method.requiredParameters)
              .add(_constructorParameter(ctx, param));
        }

        var buf = StringBuffer('return ${ctx.modelClassName}(');
        buf.write(_ownConstructorArguments(ctx));
        var i = 0;

        // Add named parameters
        for (var field in ctx.fields) {
          method.optionalParameters.add(
            Parameter((b) {
              b
                ..name = field.name!
                ..named = true
                ..type = convertTypeReference(
                  field.type,
                  forceNullable: true,
                  library: ctx.clazz.library,
                );
            }),
          );

          if (i++ > 0) buf.write(', ');
          buf.write('${field.name}: ${field.name} ?? this.${field.name}');
        }

        buf.write(');');
        method.body = Code(buf.toString());
      }),
    );
  }

  /// The equality of [type], in code generated in [library], or `null` of
  /// a type that [nullable] compares with `==`.
  static String? generateEquality(
    DartType type, [
    bool nullable = false,
    LibraryElement? library,
  ]) {
    String typeName(DartType t) => typeIn(t, library);
    if (type is InterfaceType) {
      if (const TypeChecker.typeNamed(List).isAssignableFromType(type)) {
        if (type.typeArguments.length == 1) {
          var eq = generateEquality(type.typeArguments[0], false, library);
          return 'ListEquality<${typeName(type.typeArguments[0])}>($eq)';
        } else {
          return 'ListEquality()';
        }
      } else if (const TypeChecker.typeNamed(Map).isAssignableFromType(type)) {
        if (type.typeArguments.length == 2) {
          var keq = generateEquality(type.typeArguments[0], false, library),
              veq = generateEquality(type.typeArguments[1], false, library);
          return 'MapEquality<${typeName(type.typeArguments[0])}, '
              '${typeName(type.typeArguments[1])}>(keys: $keq, values: $veq)';
        } else {
          return 'MapEquality()';
        }
      }

      return nullable ? null : 'DefaultEquality<${typeName(type)}>()';
    } else {
      return 'DefaultEquality()';
    }
  }

  /// Returns a function that writes the code that compares two values of [type],
  /// given the code of each.
  static String Function(String, String) generateComparator(
    DartType type, [
    LibraryElement? library,
  ]) {
    if (type is! InterfaceType || type.element.displayName == 'dynamic') {
      return (a, b) => '$a == $b';
    }
    var eq = generateEquality(type, true, library);
    if (eq == null) return (a, b) => '$a == $b';
    return (a, b) => '$eq.equals($a, $b)';
  }

  /// Adds a `hashCode` of the fields to [clazz].
  void generateHashCode(BuildContext? ctx, ClassBuilder clazz) {
    clazz.methods.add(
      Method((method) {
        method
          ..name = 'hashCode'
          ..type = MethodType.getter
          ..returns = refer('int')
          ..annotations.add(refer('override'))
          ..body = refer('Object')
              .property('hashAll')
              .call([
                literalList(
                  ctx!.fields.map((f) {
                    // A collection, which == compares by its contents, by
                    // its length, which equal ones have: not by its contents,
                    // which would recurse forever in a cycle of models, and
                    // be of every byte of a large list.
                    // Only a List or a Map, which has a length, as a
                    // `dynamic`, a function or a record field, which == also
                    // compares with an equality, has none.
                    var name = f.name ?? '';
                    var collection =
                        f.type is InterfaceType &&
                        (const TypeChecker.typeNamed(List)
                                .isAssignableFromType(f.type) ||
                            const TypeChecker.typeNamed(Map)
                                .isAssignableFromType(f.type));
                    var nullable =
                        f.type.nullabilitySuffix == NullabilitySuffix.question;
                    return !collection
                        ? refer(name)
                        : CodeExpression(
                            Code('$name${nullable ? '?' : ''}.length'),
                          );
                  }),
                ),
              ])
              .returned
              .statement;
      }),
    );
  }

  /// Adds a `toString` that lists the fields to [clazz].
  void generateToString(BuildContext? ctx, ClassBuilder clazz) {
    clazz.methods.add(
      Method((b) {
        b
          ..name = 'toString'
          ..returns = refer('String')
          ..annotations.add(refer('override'))
          ..body = Block((b) {
            var buf = StringBuffer('\'${ctx!.modelClassName}(');
            var i = 0;
            for (var field in ctx.fields) {
              if (i++ > 0) buf.write(', ');
              buf.write('${field.name}=\$${field.name}');
            }
            buf.write(')\'');
            b.addExpression(CodeExpression(Code(buf.toString())).returned);
          });
      }),
    );
  }

  /// Adds an `operator ==` that compares the fields to [clazz].
  void generateEqualsOperator(
    BuildContext? ctx,
    ClassBuilder clazz,
    LibraryBuilder file,
  ) {
    clazz.methods.add(
      Method((method) {
        method
          ..name = 'operator =='
          ..annotations.add(refer('override'))
          ..returns = Reference('bool')
          ..requiredParameters.add(Parameter((b) => b.name = 'other'));

        var buf = ['other is ${ctx!.originalClassName}'];

        buf.addAll(
          ctx.fields.map((f) {
            return generateComparator(f.type, ctx.clazz.library)(
              'other.${f.name}',
              f.name!,
            );
          }),
        );

        method.body = Code('return ${buf.join('&&')};');
      }),
    );
  }
}
