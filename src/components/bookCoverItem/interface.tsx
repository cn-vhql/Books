import BookModel from "../../models/Book";
import { RouteComponentProps } from "react-router-dom";

export interface BookCoverProps extends RouteComponentProps<any> {
  book: BookModel;
  currentBook?: BookModel;
  isActionDialogTarget?: boolean;
  isOpenActionDialog: boolean;
  isServerMode?: boolean;
  isCollapsed: boolean;
  isSelectBook: boolean;
  isSelected: boolean;
  selectedBooks: string[];
  refreshBookKey: string;
  allBooks?: BookModel[];
  bookIndex?: number;
  handleSelectBook: (isSelectBook: boolean) => void;
  handleRefreshBookCover: (key: string) => void;
  handleReadingBook: (book: BookModel) => void;
  handleActionDialog: (isShowActionDialog: boolean) => void;
  handleDetailDialog?: (isShow: boolean) => void;
  t: (title: string) => string;
  handleSelectedBooks: (selectedBooks: string[]) => void;
  handleDeleteDialog: (isShow: boolean) => void;
}
export interface BookCoverState {
  isHover: boolean;

  isFavorite: boolean;
  left: number;
  top: number;
  direction: string;
  desc: string;
  cover: string;
  isCoverExist: boolean;
  isBookOffline: boolean;
}
