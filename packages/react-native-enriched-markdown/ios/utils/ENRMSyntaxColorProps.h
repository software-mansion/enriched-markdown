#pragma once

#import "CodeBlockHighlighter.hpp"
#import "ENRMUIKit.h"
#import <React/RCTConversions.h>

/// Writes the syntax colors that changed to `style`. Codegen makes a struct of its own for each component's colors.
template <typename Style, typename SyntaxColors>
static inline BOOL ENRMApplySyntaxColors(Style *style, const SyntaxColors &newColors, const SyntaxColors &oldColors)
{
  BOOL changed = NO;
#define ENRM_SET_SYNTAX_COLOR(field, token)                                                                            \
  if (newColors.field != oldColors.field) {                                                                            \
    [style setCodeBlockSyntaxColor:RCTUIColorFromSharedColor(newColors.field)                                          \
                          forToken:(NSInteger)Markdown::HighlightTokenType::token];                                    \
    changed = YES;                                                                                                     \
  }
  ENRM_SET_SYNTAX_COLOR(keyword, Keyword)
  ENRM_SET_SYNTAX_COLOR(operatorColor, Operator)
  ENRM_SET_SYNTAX_COLOR(punctuation, Punctuation)
  ENRM_SET_SYNTAX_COLOR(string, String)
  ENRM_SET_SYNTAX_COLOR(number, Number)
  ENRM_SET_SYNTAX_COLOR(constant, Constant)
  ENRM_SET_SYNTAX_COLOR(comment, Comment)
  ENRM_SET_SYNTAX_COLOR(function, Function)
  ENRM_SET_SYNTAX_COLOR(type, Type)
  ENRM_SET_SYNTAX_COLOR(variable, Variable)
  ENRM_SET_SYNTAX_COLOR(property, Property)
  ENRM_SET_SYNTAX_COLOR(tag, Tag)
  ENRM_SET_SYNTAX_COLOR(attribute, Attribute)
  ENRM_SET_SYNTAX_COLOR(embedded, Embedded)
#undef ENRM_SET_SYNTAX_COLOR
  return changed;
}
