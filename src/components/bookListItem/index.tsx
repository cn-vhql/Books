import { connect } from "react-redux";
import {
  handleEditDialog,
  handleDeleteDialog,
  handleAddDialog,
  handleReadingBook,
  handleFetchBooks,
  handleSelectedBooks,
  handleSelectBook,
  handleActionDialog,
  handleRefreshBookCover,
  handleDetailDialog,
} from "../../store/actions";
import { withTranslation } from "react-i18next";

import { stateType } from "../../store";
import BookListItem from "./component";
import BookModel from "../../models/Book";
import { withRouter } from "react-router-dom";
const mapStateToProps = (
  state: stateType,
  ownProps: { book: BookModel }
) => {
  const currentBookKey = state.book.currentBook
    ? state.book.currentBook.key
    : "";
  return {
    percentage: state.progressPanel.percentage,
    // Select a boolean rather than the whole currentBook object: subscribing to
    // currentBook made every item re-render whenever a different book was
    // clicked. Only the dialog target and the previous target need to update.
    isActionDialogTarget:
      !!state.book.isOpenActionDialog &&
      !!currentBookKey &&
      ownProps.book.key === currentBookKey,
    isSelectBook: state.manager.isSelectBook,
    selectedBooks: state.manager.selectedBooks,
    isOpenActionDialog: state.book.isOpenActionDialog,
    refreshBookKey: state.manager.refreshBookKey,
    isServerMode: state.manager.isServerMode,
  };
};
const actionCreator = {
  handleReadingBook,
  handleDetailDialog,
  handleEditDialog,
  handleDeleteDialog,
  handleAddDialog,
  handleActionDialog,
  handleSelectBook,
  handleFetchBooks,
  handleSelectedBooks,
  handleRefreshBookCover,
};
export default connect(
  mapStateToProps,
  actionCreator
)(withTranslation()(withRouter(BookListItem as any) as any) as any);
